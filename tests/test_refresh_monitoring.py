"""Offline refresh monitoring tests. Every database connection is mocked.

python -B -m unittest discover -s tests -p test_refresh_monitoring.py -v
No SQL, refresh, .env reads, network access or real database fixtures.
"""

from argparse import Namespace
from contextlib import ExitStack, redirect_stderr, redirect_stdout
from datetime import datetime, timezone
import io
import re
import unittest
from unittest.mock import MagicMock, Mock, patch
import uuid

from scripts import refresh_reporting as refresh


SNAPSHOT = datetime(2026, 12, 4, 12, 0, tzinfo=timezone.utc)
RUN_ID = uuid.UUID("ef920d42-e643-4383-af03-e9b41a562a37")


def fake_connection():
    connection = MagicMock()
    cursor = connection.cursor.return_value.__enter__.return_value
    cursor.rowcount = 1
    return connection, cursor


class MonitoringHelpersTests(unittest.TestCase):
    def setUp(self):
        self.connection, self.cursor = fake_connection()

    def test_monitoring_connection_is_independent_autocommit_with_identity_guard(self):
        self.cursor.fetchone.return_value = (True,)
        credentials = {"test_configuration": "mocked"}
        with patch.object(refresh, "connect", return_value=self.connection) as connect:
            result = refresh.open_monitoring("healthtech", "healthtech_reporting", credentials, Mock())
        self.assertIs(result, self.connection)
        connect.assert_called_once_with("healthtech_reporting", credentials)
        self.assertIs(self.connection.autocommit, True)
        self.cursor.execute.assert_called_once_with("SELECT current_database() = %s", ("healthtech_reporting",))
        self.connection.commit.assert_not_called()
        self.connection.rollback.assert_not_called()

    def test_invalid_pair_cannot_open_monitoring(self):
        with patch.object(refresh, "connect") as connect:
            with self.assertRaises(refresh.RefreshError):
                refresh.open_monitoring("healthtech", "healthtech", {}, Mock())
        connect.assert_not_called()

    def test_monitoring_identity_failure_closes_connection(self):
        self.cursor.fetchone.return_value = (False,)
        with patch.object(refresh, "connect", return_value=self.connection):
            with self.assertRaisesRegex(refresh.RefreshError, "monitoring_database"):
                refresh.open_monitoring("healthtech", "healthtech_reporting", {}, Mock())
        self.connection.close.assert_called_once()

    def test_monitoring_setup_cleanup_cannot_mask_identity_error(self):
        self.cursor.fetchone.return_value = (False,)
        self.connection.close.side_effect = RuntimeError("private diagnostic")
        logger = Mock()
        with patch.object(refresh, "connect", return_value=self.connection):
            with self.assertRaisesRegex(refresh.RefreshError, "monitoring_database"):
                refresh.open_monitoring("healthtech", "healthtech_reporting", {}, logger)
        self.assertNotIn("private diagnostic", str(logger.mock_calls))

    def test_connection_session_setup_failure_closes_allocated_connection(self):
        self.connection.set_session.side_effect = RuntimeError("setup failed")
        self.connection.close.side_effect = RuntimeError("cleanup failed")
        with patch.object(refresh.psycopg2, "connect", return_value=self.connection):
            with self.assertRaisesRegex(RuntimeError, "^setup failed$"):
                refresh.connect("healthtech_reporting", {})
        self.connection.close.assert_called_once()

    def test_running_insert_is_parameterized_and_uses_database_clock(self):
        refresh.record_run_start(self.connection, str(RUN_ID), "healthtech", "healthtech_reporting")
        query, params = self.cursor.execute.call_args.args
        self.assertIn("clock_timestamp()", query)
        self.assertIn("'running'", query)
        self.assertEqual(params, (str(RUN_ID), "healthtech", "healthtech_reporting"))
        self.assertNotIn(str(RUN_ID), query)
        self.connection.commit.assert_not_called()  # connection is autocommit

    def test_missing_insert_acknowledgement_is_an_error(self):
        self.cursor.rowcount = 0
        with self.assertRaisesRegex(refresh.RefreshError, "monitoring_start_not_recorded"):
            refresh.record_run_start(self.connection, str(RUN_ID), "healthtech", "healthtech_reporting")

    def test_progress_update_records_snapshot_and_dynamic_sum(self):
        counts = {"specialties": 12, "departments": 33, "patients": 7}
        refresh.update_run(self.connection, str(RUN_ID), SNAPSHOT, counts)
        query, params = self.cursor.execute.call_args.args
        self.assertIn("WHERE run_id = %s::uuid AND status = 'running'", query)
        self.assertEqual(params[:5], ("running", "running", None, SNAPSHOT, 52))
        self.assertEqual(params[5].adapted, counts)
        counts["patients"] = 999
        self.assertEqual(params[5].adapted["patients"], 7)

    def test_terminal_updates_record_duration_and_database_finish_time(self):
        for status in ("succeeded", "failed", "skipped", "outcome_unknown"):
            with self.subTest(status=status), patch.object(refresh.time, "monotonic", return_value=102.75):
                refresh.update_run(self.connection, str(RUN_ID), SNAPSHOT, {}, status=status,
                                   started=100.25, failure_phase="validation",
                                   error_summary="RefreshError", sqlstate="23514", skip_reason="refresh_lock_held")
                query, params = self.cursor.execute.call_args.args
                self.assertIn("ELSE clock_timestamp() END", query)
                self.assertEqual(params[:3], (status, status, 2500))
                self.assertEqual(params[6:10], ("validation", "RefreshError", "23514", "refresh_lock_held"))

    def test_terminal_row_cannot_be_silently_overwritten(self):
        self.cursor.rowcount = 0
        with self.assertRaisesRegex(refresh.RefreshError, "monitoring_run_not_running"):
            refresh.update_run(self.connection, str(RUN_ID), SNAPSHOT, {})

    def test_invalid_status_is_rejected_before_sql(self):
        with self.assertRaises(refresh.RefreshError):
            refresh.update_run(self.connection, str(RUN_ID), SNAPSHOT, {}, status="not_a_status")
        self.cursor.execute.assert_not_called()

    def test_records_processed_matches_reference_totals_without_hardcoding_runtime(self):
        for values, expected in (
            ([12, 33, 318, 40520, 138688, 255612, 126377, 136612], 698172),
            ([12, 33, 318, 40520, 554752, 1022448, 505508, 546448], 2670039),
            ([12, 33, 318, 40520, 1664256, 3067344, 1516524, 1639344], 7928351),
        ):
            self.assertEqual(refresh.records_processed(dict(zip(refresh.SOURCE_TABLES, values))), expected)
        self.assertEqual(refresh.records_processed({}), 0)
        self.assertEqual(refresh.records_processed({"patients": 3}), 3)

    def test_target_counts_and_invalid_source_counts_are_rejected(self):
        for counts in ({"fact_encounter": 1}, {"patients": -1}, {"patients": 1.5}, {"patients": True}):
            with self.subTest(counts=counts), self.assertRaises(refresh.RefreshError):
                refresh.records_processed(counts)

    def test_duration_uses_monotonic_milliseconds(self):
        with patch.object(refresh.time, "monotonic", return_value=42.75), \
                patch.object(refresh.time, "time", side_effect=AssertionError("wall clock not allowed")):
            self.assertEqual(refresh.duration_ms(40.25), 2500)

    def test_failure_information_never_contains_raw_driver_message(self):
        class DatabaseProblem(Exception):
            pgcode = "23514"
        error = DatabaseProblem("private SQL parameter and credential")
        self.assertEqual(refresh.sanitized_failure(error), ("DatabaseProblem", "23514"))
        self.assertEqual(refresh.sanitized_failure(refresh.RefreshError("provider_intervals")),
                         ("provider_intervals", None))
        self.assertEqual(refresh.sanitized_failure(refresh.RefreshError("private value: secret")),
                         ("refresh_error", None))
        error.pgcode = "untrusted diagnostic"
        self.assertEqual(refresh.sanitized_failure(error), ("DatabaseProblem", None))


class ExtractionProgressTests(unittest.TestCase):
    def execute_extraction(self, *, verification_failure=None, fetch_failure=None, callback=None):
        source = MagicMock()
        target = MagicMock()
        progress = []
        sizes = {table: index for index, table in enumerate(refresh.SOURCE_TABLES)}

        def cursor_for_table(*, name):
            table = name.removeprefix("extract_")
            cursor = MagicMock()
            rows = [(None,)] * sizes[table]  # synthetic values; never clinical data
            batches = [rows[:2], rows[2:], []] if len(rows) > 2 else [rows, []]
            if fetch_failure == table:
                batches = [[(None,)], RuntimeError("private batch diagnostic")]
            cursor.__enter__.return_value.fetchmany.side_effect = batches
            return cursor

        def verify(_target, label, _query, _parameters):
            if label == "extraction_count_" + str(verification_failure):
                raise refresh.RefreshError("extraction_count_mismatch")

        def on_table(table, count):
            progress.append((table, count))
            if callback:
                callback(table, count)

        source.cursor.side_effect = cursor_for_table
        with patch.object(refresh.sql.Composed, "as_string", return_value="mocked staging INSERT"), \
                patch.object(refresh, "execute_values"), patch.object(refresh, "require", side_effect=verify):
            try:
                result = refresh.extract(source, target, 2, Mock(), on_table=on_table)
            except Exception as error:
                return None, progress, sizes, error
        return result, progress, sizes, None

    def test_all_eight_completed_tables_accumulate_once_even_with_multiple_batches(self):
        result, progress, expected, error = self.execute_extraction()
        self.assertIsNone(error)
        self.assertEqual(result, expected)
        self.assertEqual(progress, list(expected.items()))
        self.assertEqual(refresh.records_processed(result), sum(range(8)))

    def test_verification_failure_excludes_incomplete_table_and_preserves_prior_progress(self):
        result, progress, _, error = self.execute_extraction(verification_failure="providers")
        self.assertIsNone(result)
        self.assertIsInstance(error, refresh.RefreshError)
        self.assertEqual(progress, [("specialties", 0), ("departments", 1)])

    def test_partially_fetched_table_does_not_contribute(self):
        _, progress, _, error = self.execute_extraction(fetch_failure="providers")
        self.assertIsInstance(error, RuntimeError)
        self.assertEqual(progress, [("specialties", 0), ("departments", 1)])

    def test_monitoring_callback_failure_stops_extraction(self):
        def fail(table, count):
            if table == "departments":
                raise RuntimeError("monitor unavailable")
        _, progress, _, error = self.execute_extraction(callback=fail)
        self.assertIsInstance(error, RuntimeError)
        self.assertEqual(progress, [("specialties", 0), ("departments", 1)])


class RefreshLifecycleTests(unittest.TestCase):
    def execute_run(self, *, lock=True, configure=None, extract_error=None, commit_error=None):
        args = Namespace(source_db="healthtech", destination_db="healthtech_reporting",
                         batch_size=2, verify_idempotency=False)
        target, target_cur = fake_connection()
        source, source_cur = fake_connection()
        monitoring, monitor_cur = fake_connection()
        target_cur.fetchone.side_effect = [(True,), (lock,), (True,)]
        target_cur.fetchall.return_value = []
        source_cur.fetchone.return_value = (True, SNAPSHOT, "mock snapshot")
        logger = Mock()
        events = []

        def monitoring_execute(query, params=None):
            if "INSERT INTO reporting.refresh_run_history" in query:
                events.append(("start", params[0]))
            elif "UPDATE reporting.refresh_run_history" in query:
                events.append(("history", params[0], params))

        def connect(database, credentials, **kwargs):
            events.append(("connect", database, kwargs))
            return source if kwargs.get("source") else target

        def commit():
            events.append(("commit",))
            if commit_error:
                raise commit_error

        def extraction(_source, _cur, _batch_size, _logger, *, on_table):
            on_table("specialties", 2)
            on_table("patients", 3)
            if extract_error:
                raise extract_error

        monitor_cur.execute.side_effect = monitoring_execute
        target.commit.side_effect = commit
        target.rollback.side_effect = lambda: events.append(("rollback",))
        env = dict(target=target, source=source, monitoring=monitoring, monitor_cur=monitor_cur,
                   target_cur=target_cur, source_cur=source_cur, events=events, logger=logger, args=args)
        if configure:
            configure(env, monitoring_execute)
        with ExitStack() as stack:
            # Defense in depth: unexpected driver use is a test failure, never
            # a real connection. Existing orchestration helpers are mocked.
            driver = stack.enter_context(patch.object(refresh.psycopg2, "connect",
                                                     side_effect=AssertionError("live database forbidden")))
            stack.enter_context(patch.object(refresh, "read_credentials", return_value={}))
            stack.enter_context(patch.object(refresh, "open_monitoring", return_value=monitoring))
            stack.enter_context(patch.object(refresh, "connect", side_effect=connect))
            for name in ("validate_provider", "save_existing_dimensions", "validate"):
                stack.enter_context(patch.object(refresh, name))
            stack.enter_context(patch.object(refresh, "extract", side_effect=extraction))
            uuid4 = stack.enter_context(patch.object(refresh.uuid, "uuid4", return_value=RUN_ID))
            stack.enter_context(redirect_stdout(io.StringIO()))
            stack.enter_context(redirect_stderr(io.StringIO()))
            env["result"] = refresh.run(args, logger)
            uuid4.assert_called_once_with()
            driver.assert_not_called()
        return env

    def terminal(self, env):
        return [e for e in env["events"] if e[0] == "history" and e[1] != "running"]

    def test_one_uuid_links_start_progress_and_success_after_commit(self):
        env = self.execute_run()
        self.assertEqual(env["result"], 0)
        self.assertEqual(env["events"][0], ("start", str(RUN_ID)))
        terminal, = self.terminal(env)
        self.assertEqual(terminal[1], "succeeded")
        self.assertLess(env["events"].index(("commit",)), env["events"].index(terminal))
        self.assertEqual(terminal[2][3:5], (SNAPSHOT, 5))
        self.assertEqual(terminal[2][5].adapted, {"specialties": 2, "patients": 3})
        self.assertTrue(all(e[2][-1] == str(RUN_ID) for e in env["events"] if e[0] == "history"))
        env["target"].rollback.assert_not_called()
        lock_calls = [c for c in env["target_cur"].execute.call_args_list if "pg_try_advisory_xact_lock" in str(c)]
        self.assertEqual(lock_calls[0].args[1], refresh.REFRESH_LOCK)
        self.assertNotIn("advisory", str(env["monitor_cur"].execute.call_args_list))

    def test_progress_persists_snapshot_then_each_complete_table(self):
        env = self.execute_run()
        progress = [e[2] for e in env["events"] if e[:2] == ("history", "running")]
        self.assertEqual([p[4] for p in progress], [0, 2, 5])
        self.assertTrue(all(p[3] == SNAPSHOT for p in progress))

    def test_source_identity_failure_does_not_record_an_unverified_snapshot(self):
        def configure(env, _normal):
            env["source_cur"].fetchone.return_value = (False, SNAPSHOT, "wrong source")
        env = self.execute_run(configure=configure)
        terminal, = self.terminal(env)
        self.assertEqual(terminal[1], "failed")
        self.assertIsNone(terminal[2][3])
        self.assertEqual(terminal[2][4], 0)
        env["target"].commit.assert_not_called()

    def test_snapshot_monitoring_failure_rolls_back_before_extraction(self):
        def configure(env, normal):
            def execute(query, params=None):
                if params and params[0] == "running":
                    raise RuntimeError("snapshot monitoring unavailable")
                normal(query, params)
            env["monitor_cur"].execute.side_effect = execute
        env = self.execute_run(configure=configure)
        terminal, = self.terminal(env)
        self.assertEqual(terminal[1], "failed")
        self.assertEqual(terminal[2][6], "monitoring_snapshot")
        self.assertEqual(terminal[2][4], 0)
        env["target"].rollback.assert_called_once()
        env["target"].commit.assert_not_called()

    def test_idempotency_pass_does_not_add_extraction_counts(self):
        def configure(env, _normal):
            env["args"].verify_idempotency = True
        with patch.object(refresh, "verify_idempotency") as repeat:
            env = self.execute_run(configure=configure)
        repeat.assert_called_once()
        self.assertEqual(self.terminal(env)[0][2][4], 5)

    def test_sqlstate_persists_without_sensitive_failure_text(self):
        class FakeDriverError(Exception):
            pgcode = "23514"
        env = self.execute_run(extract_error=FakeDriverError("private source row"))
        params = self.terminal(env)[0][2]
        self.assertEqual(params[7:9], ("FakeDriverError", "23514"))
        self.assertNotIn("private source row", str(env["logger"].mock_calls))

    def test_failure_rolls_back_before_independent_failed_record(self):
        env = self.execute_run(extract_error=RuntimeError("private clinical parameter"))
        self.assertEqual(env["result"], 1)
        terminal, = self.terminal(env)
        self.assertEqual(terminal[1], "failed")
        self.assertEqual(terminal[2][6:8], ("extraction", "RuntimeError"))
        self.assertEqual(terminal[2][4], 5)
        self.assertLess(env["events"].index(("rollback",)), env["events"].index(terminal))
        env["target"].commit.assert_not_called()
        self.assertNotIn("private clinical parameter", str(env["logger"].mock_calls))
        self.assertNotIn("private clinical parameter", str(env["monitor_cur"].execute.call_args_list))

    def test_keyboard_interrupt_is_failed_with_original_exit_code(self):
        env = self.execute_run(extract_error=KeyboardInterrupt())
        self.assertEqual(env["result"], 130)
        self.assertEqual(self.terminal(env)[0][1], "failed")

    def test_skip_never_opens_source_or_publishes(self):
        env = self.execute_run(lock=False)
        self.assertEqual(env["result"], 0)
        terminal, = self.terminal(env)
        self.assertEqual(terminal[1], "skipped")
        self.assertEqual(terminal[2][9], "refresh_lock_held")
        self.assertEqual(terminal[2][4], 0)
        self.assertIsNone(terminal[2][3])
        env["source"].cursor.assert_not_called()
        env["target"].rollback.assert_called_once()
        env["target"].commit.assert_not_called()
        self.assertNotIn("publication_metadata", str(env["target_cur"].execute.call_args_list))

    def test_commit_acknowledgement_error_is_unknown_without_rollback(self):
        env = self.execute_run(commit_error=RuntimeError("private commit diagnostic"))
        self.assertEqual(env["result"], 1)
        terminal, = self.terminal(env)
        self.assertEqual(terminal[1], "outcome_unknown")
        self.assertEqual(terminal[2][6:8], ("publication_commit", "RuntimeError"))
        env["target"].rollback.assert_not_called()

    def test_metadata_statement_error_before_commit_is_definite_failure(self):
        def configure(env, _normal):
            def execute(query, params=None):
                if isinstance(query, str) and "INSERT INTO reporting.publication_metadata" in query:
                    raise RuntimeError("private metadata diagnostic")
            env["target_cur"].execute.side_effect = execute
        env = self.execute_run(configure=configure)
        self.assertEqual(self.terminal(env)[0][1], "failed")
        self.assertEqual(self.terminal(env)[0][2][6], "publication_metadata")
        env["target"].commit.assert_not_called()
        env["target"].rollback.assert_called_once()

    def test_initial_history_failure_prevents_publication_connection(self):
        def configure(env, _normal):
            env["monitor_cur"].execute.side_effect = RuntimeError("private connection diagnostic")
        env = self.execute_run(configure=configure)
        self.assertEqual(env["result"], 1)
        self.assertFalse(any(e[0] == "connect" for e in env["events"]))
        env["target"].commit.assert_not_called()
        env["monitoring"].close.assert_called_once()

    def test_monitoring_connection_failure_prevents_publication(self):
        args = Namespace(source_db="healthtech", destination_db="healthtech_reporting")
        with patch.object(refresh, "read_credentials", return_value={}), \
                patch.object(refresh, "open_monitoring", side_effect=RuntimeError("private failure")), \
                patch.object(refresh, "connect") as connect, redirect_stderr(io.StringIO()):
            self.assertEqual(refresh.run(args, Mock()), 1)
        connect.assert_not_called()

    def test_extraction_monitoring_failure_stops_publication_and_records_failure(self):
        def configure(env, normal):
            def execute(query, params=None):
                if params and params[0] == "running" and len(params) > 4 and params[4] == 2:
                    raise RuntimeError("private monitoring diagnostic")
                normal(query, params)
            env["monitor_cur"].execute.side_effect = execute
        env = self.execute_run(configure=configure)
        terminal, = self.terminal(env)
        self.assertEqual(terminal[1], "failed")
        self.assertEqual(terminal[2][6], "monitoring_extraction")
        self.assertEqual(terminal[2][4], 2)
        env["target"].commit.assert_not_called()
        env["target"].rollback.assert_called_once()

    def test_postcommit_monitoring_failure_does_not_rollback_or_mark_failed(self):
        def configure(env, normal):
            def execute(query, params=None):
                if params and params[0] == "succeeded":
                    raise RuntimeError("private postcommit diagnostic")
                normal(query, params)
            env["monitor_cur"].execute.side_effect = execute
        env = self.execute_run(configure=configure)
        self.assertEqual(env["result"], 0)
        env["target"].commit.assert_called_once()
        env["target"].rollback.assert_not_called()
        self.assertEqual(self.terminal(env), [])
        logs = str(env["logger"].mock_calls)
        self.assertIn("monitoring_update_failed", logs)
        self.assertIn("reconcile_publication_metadata", logs)
        self.assertNotIn("private postcommit diagnostic", logs)

    def test_cursor_cleanup_error_after_commit_cannot_misclassify_publication(self):
        def configure(env, _normal):
            env["target"].cursor.return_value.__exit__.side_effect = RuntimeError("private cursor cleanup")
        env = self.execute_run(configure=configure)
        self.assertEqual(env["result"], 0)
        env["target"].commit.assert_called_once()
        env["target"].rollback.assert_not_called()
        self.assertEqual(self.terminal(env), [])
        self.assertIn("monitoring_update_failed", str(env["logger"].mock_calls))

    def test_failure_to_record_unknown_outcome_does_not_trigger_rollback(self):
        def configure(env, normal):
            def execute(query, params=None):
                if params and params[0] == "outcome_unknown":
                    raise RuntimeError("monitor disconnected")
                normal(query, params)
            env["monitor_cur"].execute.side_effect = execute
        env = self.execute_run(configure=configure, commit_error=RuntimeError("acknowledgement lost"))
        self.assertEqual(env["result"], 1)
        env["target"].rollback.assert_not_called()
        self.assertIn("OUTCOME_UNKNOWN", str(env["logger"].mock_calls))

    def test_skip_monitoring_failure_is_never_reclassified_as_failed(self):
        def configure(env, normal):
            def execute(query, params=None):
                if params and params[0] == "skipped":
                    raise RuntimeError("monitor update unavailable")
                normal(query, params)
            env["monitor_cur"].execute.side_effect = execute
        env = self.execute_run(lock=False, configure=configure)
        self.assertEqual(env["result"], 0)
        self.assertEqual(self.terminal(env), [])
        env["source"].cursor.assert_not_called()

    def test_failure_monitoring_and_cleanup_errors_do_not_hide_original_error(self):
        def configure(env, normal):
            def execute(query, params=None):
                if params and params[0] == "failed":
                    raise RuntimeError("private secondary error")
                normal(query, params)
            env["monitor_cur"].execute.side_effect = execute
            env["target"].rollback.side_effect = RuntimeError("private rollback error")
            env["target"].close.side_effect = RuntimeError("private close error")
            env["monitoring"].close.side_effect = RuntimeError("private monitor close error")
        env = self.execute_run(configure=configure, extract_error=refresh.RefreshError("original_check"))
        self.assertEqual(env["result"], 1)
        self.assertIn("original_check", str(env["logger"].mock_calls))
        self.assertNotIn("private", str(env["logger"].mock_calls))
        for name in ("source", "target", "monitoring"):
            env[name].close.assert_called_once()

    def test_connections_close_after_success_failure_skip_and_unknown(self):
        for options in ({}, {"extract_error": RuntimeError()}, {"lock": False}, {"commit_error": RuntimeError()}):
            with self.subTest(options=options):
                env = self.execute_run(**options)
                env["target"].close.assert_called_once()
                env["monitoring"].close.assert_called_once()
                if options.get("lock") is not False:
                    env["source"].close.assert_called_once()


class MonitoringSQLStaticTests(unittest.TestCase):
    def test_ddl_and_validator_preserve_original_tables_and_cover_monitoring_structure(self):
        ddl = (refresh.ROOT / "sql/04_reporting_ddl/09_create_refresh_run_history.sql").read_text(encoding="utf-8")
        validator = (refresh.ROOT / "sql/04_reporting_ddl/08_validate_reporting_structure.sql").read_text(encoding="utf-8")
        self.assertIn("BEGIN;", ddl)
        self.assertIn("COMMIT;", ddl)
        self.assertNotRegex(ddl, r"(?im)^\s*(?:ALTER|DROP|TRUNCATE)\s")
        self.assertNotIn("CREATE TABLE IF NOT EXISTS", ddl)
        self.assertEqual(re.findall(r"CREATE TABLE ([\w.]+)", ddl), ["reporting.refresh_run_history"])
        checks = re.findall(r"CONSTRAINT (ck_refresh_history_\w+)", ddl)
        self.assertEqual(len(checks), 8)
        self.assertTrue(all(name in validator for name in checks))
        for name in ("idx_refresh_history_started", "idx_refresh_history_snapshot", "idx_refresh_history_running"):
            self.assertIn(name, ddl)
            self.assertIn(name, validator)
        self.assertIn("17 tables, 98 columns, 58 constraints and 19 explicit indexes", validator)
        self.assertIn("actual.atthasdef <> (expected.default_expression IS NOT NULL)", validator)
        self.assertIn("expected.not_null <> actual.not_null", validator)
        self.assertIn("BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY", validator)
        table_block = validator.split("AS phase48_tables", 1)[1].split(
            ") AS specification(table_name, column_specs, primary_columns)", 1)[0]
        tables = re.findall(r"\('([a-z_]+)', ARRAY\[(.*?)\], ARRAY\[(.*?)\]\)", table_block, re.S)
        self.assertEqual(len(tables), 17)
        self.assertEqual(sum(len(re.findall(r"'[^']+'", columns)) for _, columns, _ in tables), 98)
        original = [(name, columns) for name, columns, _ in tables if name != "refresh_run_history"]
        self.assertEqual(len(original), 16)
        self.assertEqual(sum(len(re.findall(r"'[^']+'", columns)) for _, columns in original), 84)


if __name__ == "__main__":
    unittest.main()
