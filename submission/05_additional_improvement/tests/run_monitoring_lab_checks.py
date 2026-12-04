"""Explicitly authorized LOCAL lab integration checks. Never unittest-discovered.

Run only after reviewing the environment and installing the additive DDL:
python -B tests/run_monitoring_lab_checks.py --execute-local-de04-monitoring-tests
Uses the existing refresh.run(), not a second refresh implementation.
The injected cursor is confined to this test process; normal refreshes cannot
enable it. No source write or benchmark refresh is permitted here.
"""
import argparse
from datetime import datetime, timezone
import json
import logging
from pathlib import Path
import sys
from types import SimpleNamespace
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import psycopg2
from psycopg2.extensions import connection, cursor
from scripts import refresh_reporting as r

OUT = r.ROOT / 'results' / 'monitoring'


def save(name, value):
    (OUT / name).write_text(json.dumps(value, indent=2, default=str), encoding='utf-8')


def readonly(db):
    c = r.connect(db, r.read_credentials(), source=True)
    with c.cursor() as q:
        q.execute("SELECT current_database(),current_setting('transaction_read_only'),current_setting('server_version')")
        actual, ro, version = q.fetchone()
        assert actual == db and ro == 'on' and version.startswith('16.')
    return c


def fingerprint(db, schema, tables):
    c = readonly(db)
    result = {}
    try:
        with c.cursor() as q:
            for table in tables:
                q.execute(r.sql.SQL("SELECT count(*),md5(coalesce(string_agg(h,'' ORDER BY h),'')) "
                                    "FROM (SELECT md5(row_to_json(t)::text) h FROM {}.{} t) hashes")
                          .format(r.sql.Identifier(schema), r.sql.Identifier(table)))
                n, digest = q.fetchone()
                result[table] = {'rows': n, 'checksum': digest}
    finally:
        c.close()
    return result


def publication():
    c = readonly('healthtech_reporting')
    try:
        with c.cursor() as q:
            q.execute('SELECT last_successful_refresh_at,source_snapshot_at FROM reporting.publication_metadata WHERE metadata_id=1')
            return q.fetchone()
    finally:
        c.close()


def history(run_id):
    c = readonly('healthtech_reporting')
    try:
        with c.cursor() as q:
            q.execute('SELECT run_id::text,status,source_snapshot_at,records_processed,source_row_counts,duration_ms,'
                      'failure_phase,error_summary,sqlstate,skip_reason FROM reporting.refresh_run_history WHERE run_id=%s::uuid', (run_id,))
            row = q.fetchone()
            return dict(zip(['run_id','status','source_snapshot_at','records_processed','source_row_counts',
                             'duration_ms','failure_phase','error_summary','sqlstate','skip_reason'],row))
    finally:
        c.close()


class InjectedFailureCursor(cursor):
    def execute(self, query, vars=None):
        result = super().execute(query, vars)
        if isinstance(query, str) and 'INSERT INTO reporting.publication_metadata' in query:
            # Metadata and all reporting changes are still uncommitted. Raising
            # inside this transaction tests actual PostgreSQL rollback semantics.
            super().execute("DO $test$ BEGIN RAISE EXCEPTION USING ERRCODE='P0001', "
                            "MESSAGE='controlled_prepublication_failure'; END $test$;")
        return result


class InjectedFailureConnection(connection):
    def cursor(self, *args, **kwargs):
        kwargs.setdefault('cursor_factory', InjectedFailureCursor)
        return super().cursor(*args, **kwargs)


def check_mode(mode, logger):
    before = fingerprint('healthtech_reporting','reporting',r.DATA_TABLES)
    metadata_before = publication()
    progress, ids, source_connections = [], [], []
    driver_connect, start, update = psycopg2.connect, r.record_run_start, r.update_run
    write_connections = 0

    def driver(**kwargs):
        nonlocal write_connections
        db = kwargs.get('dbname')
        if db == 'healthtech':
            assert 'default_transaction_read_only=on' in kwargs.get('options','')
            source_connections.append(db)
        if db == 'healthtech_reporting' and 'default_transaction_read_only=on' not in kwargs.get('options',''):
            write_connections += 1
            if mode == 'failed' and write_connections == 2:
                kwargs['connection_factory'] = InjectedFailureConnection
        return driver_connect(**kwargs)

    def record_start(c, run_id, src, dst):
        start(c,run_id,src,dst)
        ids.append(run_id)
        progress.append(history(run_id))  # separate connection sees committed RUNNING

    def record_update(c, run_id, snapshot, counts, **kwargs):
        update(c,run_id,snapshot,counts,**kwargs)
        progress.append(history(run_id))

    lock = None
    try:
        if mode == 'skipped':
            lock = r.connect('healthtech_reporting',r.read_credentials())
            with lock.cursor() as q:
                q.execute('SELECT pg_try_advisory_xact_lock(%s,%s)',r.REFRESH_LOCK)
                assert q.fetchone()[0] is True
        args=SimpleNamespace(source_db='healthtech',destination_db='healthtech_reporting',batch_size=5000,verify_idempotency=False)
        with patch.object(psycopg2,'connect',driver), patch.object(r,'record_run_start',record_start), patch.object(r,'update_run',record_update):
            code = r.run(args,logger)
    finally:
        if lock is not None:
            lock.rollback()
            lock.close()
    after = fingerprint('healthtech_reporting','reporting',r.DATA_TABLES)
    metadata_after = publication()
    final = history(ids[0])
    evidence={'mode':mode,'exit_code':code,'record':final,'observations_from_independent_connections':progress,
              'source_connections_during_refresh':len(source_connections),'before':before,'after':after,
              'reporting_contents_unchanged':before==after,'publication_before':metadata_before,
              'publication_after':metadata_after,'publication_unchanged':metadata_before==metadata_after}
    save(mode+'_refresh.json',evidence)
    assert progress[0]['status']=='running'
    assert final['status']==mode
    if mode=='succeeded':
        expected=json.loads((OUT/'environment_preflight.json').read_text())['source_before']
        assert final['source_row_counts']=={t:v['rows'] for t,v in expected.items()}
        assert final['records_processed']==sum(v['rows'] for v in expected.values())
        assert final['duration_ms'] is not None and final['duration_ms']>=0
        assert metadata_after[1]==final['source_snapshot_at'] and metadata_after!=metadata_before and code==0
        assert len([p for p in progress if p['status']=='running' and p['source_row_counts']])==8
    else:
        assert before==after and metadata_before==metadata_after
        if mode=='failed':
            assert code==1 and final['failure_phase']=='publication_metadata'
            assert final['sqlstate']=='P0001' and final['error_summary']=='RaiseException'
        else:
            assert code==0 and not source_connections and final['skip_reason']=='refresh_lock_held'
    evidence['checks_passed']=True
    save(mode+'_refresh.json',evidence)
    print(mode.upper(),'PASS',ids[0],flush=True)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--execute-local-de04-monitoring-tests',action='store_true',required=True)
    args=p.parse_args()
    assert args.execute_local_de04_monitoring_tests
    OUT.mkdir(parents=True,exist_ok=True)
    baseline=json.loads((OUT/'environment_preflight.json').read_text())
    r.validate_database_pair('healthtech','healthtech_reporting')
    logger=logging.getLogger('de04.monitoring.live_checks');logger.setLevel(logging.INFO)
    handler=logging.FileHandler(OUT/'controlled_refresh_events.log',encoding='utf-8')
    formatter=logging.Formatter('%(asctime)sZ %(levelname)s %(message)s')
    import time
    formatter.converter=time.gmtime;handler.setFormatter(formatter);logger.addHandler(handler)
    for mode in ['succeeded','failed','skipped']:
        check_mode(mode,logger)
    after=fingerprint('healthtech','clinical',r.SOURCE_TABLES)
    save('source_postflight.json',{'checked_at':datetime.now(timezone.utc).isoformat(),
                                 'source_after':after,'source_unchanged':after==baseline['source_before']})
    assert after==baseline['source_before']
    print('SOURCE PROTECTION PASS',flush=True)
    handler.close();logger.removeHandler(handler)


if __name__=='__main__':
    try:
        main()
    except Exception as error:
        print('Integration check stopped:',type(error).__name__,getattr(error,'pgcode',None),
              '- inspect aggregate evidence; no raw diagnostics printed.',file=sys.stderr)
        raise SystemExit(1)
