"""Phase 5 atomic reporting refresh; running this file explicitly publishes data.

Uses only psycopg2 and the standard library. Run --help without connecting.
--verify-idempotency repeats loading of the SAME staged snapshot and compares
all 15 data tables exactly before publishing. Publication timestamps are excluded.
No scheduler is installed; manual and scheduled invocations use the same lock.
--source-db and --destination-db select one approved pair; defaults are unchanged.
Phase 9 requires 09_create_refresh_run_history.sql to be applied first. History
writes use an independent autocommit reporting connection; no live DDL is run.
"""

import argparse
import logging
import os
from pathlib import Path
import re
import sys
import time
import uuid

import psycopg2
from psycopg2 import sql
from psycopg2.extras import Json, execute_values


ROOT = Path(__file__).resolve().parents[1]
SQL_DIR = ROOT / "sql" / "05_data_loading"
# ADR-006 specifies the protocol but no numeric identifier. Designate this
# fixed two-int key for ALL refresh entry points: ASCII DE04, operation 5.
REFRESH_LOCK = (0x44453034, 5)
DATABASE_PAIRS = {
    "healthtech": "healthtech_reporting",
    "healthtech_bench_4": "healthtech_reporting_4",
    "healthtech_bench_12": "healthtech_reporting_12",
}
SOURCE_TABLES = {
    "specialties": "specialty_id specialty_name",
    "departments": "department_id department_name hospital_id hospital_name",
    "providers": "provider_id full_name department_id npi active hired_at",
    "patients": "patient_id",
    "encounters": (
        "encounter_id patient_id provider_id department_id visit_type "
        "admission_date discharge_date admission_source discharge_disposition specialty_id"
    ),
    "diagnoses": "diagnosis_id encounter_id icd10_code icd10_description",
    "procedures": "procedure_id encounter_id cpt_code cpt_description",
    "billing": (
        "billing_id encounter_id charge_amount payer_type billed_at paid_amount payment_status"
    ),
}
DIMENSIONS = {
    "dim_date": ("date_key", "full_date"),
    "dim_specialty": ("specialty_key", "specialty_id"),
    "dim_patient": ("patient_key", "patient_id"),
    "dim_visit_type": ("visit_type_key", "visit_type"),
    "dim_diagnosis": ("diagnosis_key", "icd10_code"),
    "dim_procedure": ("procedure_key", "cpt_code"),
}
DATA_TABLES = tuple(DIMENSIONS) + (
    "dim_provider", "fact_encounter", "fact_billing",
    "bridge_encounter_diagnosis", "bridge_encounter_procedure",
    "agg_monthly_specialty_activity", "agg_diagnosis_procedure",
    "agg_specialty_readmission", "agg_monthly_specialty_revenue",
)


class RefreshError(Exception):
    """Messages are fixed check labels, never database records or diagnostics."""


def validate_database_pair(source_db, destination_db):
    """Fail closed before credentials, connections or reporting writes."""
    if (source_db == destination_db or destination_db == "healthtech"
            or source_db not in DATABASE_PAIRS
            or DATABASE_PAIRS[source_db] != destination_db):
        raise RefreshError("unapproved_database_pair")


def read_credentials():
    """Read simple literal KEY=value .env entries; process environment wins.

    Supports matching single/double quotes and unquoted trailing comments.
    Does not execute shell expansion, interpolation, or escape sequences.
    """
    values = {}
    env_file = ROOT / ".env"
    if env_file.exists():
        for line in env_file.read_text(encoding="utf-8-sig").splitlines():
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            match = re.fullmatch(r"(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)", line)
            if not match:
                raise RefreshError("invalid_env_entry")
            key, value = match.groups()
            if value.startswith(("'", '"')):
                quoted = re.fullmatch(r"(['\"])(.*?)\1\s*(?:#.*)?", value)
                if not quoted:
                    raise RefreshError("invalid_env_quoting")
                value = quoted.group(2)
            else:
                value = re.split(r"\s+#", value, maxsplit=1)[0].rstrip()
            values[key] = value
    user = os.environ.get("POSTGRES_USER", values.get("POSTGRES_USER"))
    password = os.environ.get("POSTGRES_PASSWORD", values.get("POSTGRES_PASSWORD"))
    if not user or not password:
        raise RefreshError("missing_POSTGRES_USER_or_POSTGRES_PASSWORD")
    return {"user": user, "password": password}


def connect(database, credentials, *, source=False):
    connection = psycopg2.connect(
        host="127.0.0.1", port=5434, dbname=database,
        application_name="de04_reporting_refresh", connect_timeout=10,
        options="-c timezone=UTC -c search_path=pg_catalog -c client_min_messages=warning"
        + (" -c default_transaction_read_only=on" if source else ""),
        **credentials,
    )
    try:
        connection.set_session(
            isolation_level="REPEATABLE READ" if source else "READ COMMITTED",
            readonly=source, autocommit=False,
        )
    except (Exception, KeyboardInterrupt):
        # Session setup can fail after a socket is allocated. Preserve the
        # original error even if closing that connection also fails.
        try:
            connection.close()
        except (Exception, KeyboardInterrupt):
            pass
        raise
    return connection


def close_connection(connection, logger):
    if connection is not None:
        try:
            connection.close()
        except (Exception, KeyboardInterrupt):
            logger.error("connection_cleanup_failed")


def open_monitoring(source_db, destination_db, credentials, logger):
    """Independent autocommit connection; never owns the publication lock."""
    validate_database_pair(source_db, destination_db)
    connection = connect(destination_db, credentials)
    try:
        connection.autocommit = True
        with connection.cursor() as cur:
            require(cur, "monitoring_database", "SELECT current_database() = %s",
                    (destination_db,))
        return connection
    except (Exception, KeyboardInterrupt):
        close_connection(connection, logger)
        raise


def record_run_start(connection, run_id, source_db, destination_db):
    # Acknowledged autocommit INSERT is required before opening the target
    # publication connection. An ambiguous INSERT acknowledgement fails closed.
    with connection.cursor() as cur:
        cur.execute("""
            INSERT INTO reporting.refresh_run_history
                (run_id, source_database, destination_database, started_at, status)
            VALUES (%s::uuid, %s, %s, clock_timestamp(), 'running')
        """, (run_id, source_db, destination_db))
        if cur.rowcount != 1:
            raise RefreshError("monitoring_start_not_recorded")


def records_processed(counts):
    """Only complete, staging-verified extractions contribute to this metric."""
    if (not counts.keys() <= SOURCE_TABLES.keys()
            or any(type(count) is not int or count < 0 for count in counts.values())):
        raise RefreshError("invalid_source_counts")
    return sum(counts.values())


def duration_ms(started):
    return max(0, int((time.monotonic() - started) * 1000))


def sanitized_failure(error):
    # Only internal validation labels and exception class names are permitted.
    # Never use str()/repr() of a driver error, its diagnostics or traceback.
    label = str(error) if isinstance(error, RefreshError) else type(error).__name__
    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]{0,99}", label):
        label = "refresh_error"
    state = getattr(error, "pgcode", None)
    if not isinstance(state, str) or not re.fullmatch(r"[0-9A-Z]{5}", state):
        state = None
    return label, state


def update_run(connection, run_id, snapshot_at, counts, *, status="running",
               started=None, failure_phase=None, error_summary=None,
               sqlstate=None, skip_reason=None):
    if status not in {"running", "succeeded", "failed", "skipped", "outcome_unknown"}:
        raise RefreshError("invalid_monitoring_status")
    elapsed = None if status == "running" else duration_ms(started)
    with connection.cursor() as cur:
        cur.execute("""
            UPDATE reporting.refresh_run_history
            SET status = %s,
                finished_at = CASE WHEN %s = 'running' THEN NULL ELSE clock_timestamp() END,
                duration_ms = %s, source_snapshot_at = %s,
                records_processed = %s, source_row_counts = %s,
                failure_phase = %s, error_summary = %s, sqlstate = %s, skip_reason = %s
            WHERE run_id = %s::uuid AND status = 'running'
        """, (status, status, elapsed, snapshot_at, records_processed(counts),
              Json(dict(counts)), failure_phase, error_summary, sqlstate, skip_reason, run_id))
        if cur.rowcount != 1:
            raise RefreshError("monitoring_run_not_running")


def require(cur, label, query, parameters=None):
    cur.execute(query, parameters)
    if cur.fetchone()[0] is not True:
        raise RefreshError(label)


def same_rows(cur, label, actual, expected):
    """Exact multiset comparison in PostgreSQL, including NULLs and duplicates."""
    require(cur, label, sql.SQL("""
        SELECT NOT EXISTS (
            ({actual} EXCEPT ALL {expected})
            UNION ALL ({expected} EXCEPT ALL {actual})
        )
    """).format(actual=sql.SQL(actual), expected=sql.SQL(expected)))


def save_existing_dimensions(cur):
    for table, (key, natural) in DIMENSIONS.items():
        cur.execute(sql.SQL("CREATE TEMP TABLE {} ON COMMIT DROP AS SELECT {}, {} FROM reporting.{}")
                    .format(sql.Identifier("before_" + table), sql.Identifier(key),
                            sql.Identifier(natural), sql.Identifier(table)))
    cur.execute("CREATE TEMP TABLE before_dim_provider ON COMMIT DROP AS SELECT * FROM reporting.dim_provider")


def validate_provider(cur):
    require(cur, "provider_intervals", """
        SELECT NOT EXISTS (
            SELECT 1 FROM reporting.dim_provider
            WHERE provider_id IS NULL OR valid_from IS NULL OR is_current IS NULL
               OR is_current IS DISTINCT FROM (valid_to IS NULL)
               OR valid_to <= valid_from
        ) AND NOT EXISTS (
            SELECT 1 FROM (
                SELECT valid_from,
                       max(coalesce(valid_to, 'infinity'::timestamptz)) OVER (
                           PARTITION BY provider_id ORDER BY valid_from, provider_key
                           ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
                       ) AS previous_end
                FROM reporting.dim_provider
            ) intervals WHERE previous_end > valid_from
        ) AND NOT EXISTS (
            SELECT 1 FROM reporting.dim_provider GROUP BY provider_id
            HAVING count(*) FILTER (WHERE is_current) <> 1
        )
    """)


def validate_provider_mappings(cur, logger):
    """Check source evidence and version coverage without the loading view.

    Date-only encounters require one version covering the entire UTC day, with
    no other version intersecting that day. NULL is required where assignment
    evidence is insufficient; a uniquely supported mapping must not be omitted.
    """
    same_rows(cur, "provider_source_and_department_preserved", """
        SELECT encounter_id, source_provider_id, recorded_department_id
        FROM reporting.fact_encounter
    """, """
        SELECT encounter_id, provider_id, department_id FROM pg_temp.stg_encounters
    """)
    cur.execute("""
        WITH inspected AS (
            SELECT f.provider_key, e.admission_date, e.department_id,
                   s.provider_id AS matched_source_provider, h.*,
                   (e.admission_date + 1)::timestamp AT TIME ZONE 'UTC' AS day_end,
                   c.snapshot_at
            FROM reporting.fact_encounter f
            JOIN pg_temp.stg_encounters e USING (encounter_id)
            LEFT JOIN pg_temp.stg_providers s ON s.provider_id = e.provider_id
            CROSS JOIN pg_temp.refresh_context c
            CROSS JOIN LATERAL (
                SELECT count(*) AS history_count, min(p.valid_from) AS first_observed,
                       count(*) FILTER (WHERE p.valid_from IS NOT NULL
                           AND e.admission_date IS NOT NULL AND
                           tstzrange(p.valid_from, p.valid_to, '[)') &&
                           tstzrange(e.admission_date::timestamp AT TIME ZONE 'UTC',
                               (e.admission_date + 1)::timestamp AT TIME ZONE 'UTC', '[)')
                       ) AS intersecting_versions,
                       min(p.provider_key) FILTER (WHERE p.valid_from IS NOT NULL
                           AND e.admission_date IS NOT NULL AND
                           tstzrange(p.valid_from, p.valid_to, '[)') @>
                           tstzrange(e.admission_date::timestamp AT TIME ZONE 'UTC',
                               (e.admission_date + 1)::timestamp AT TIME ZONE 'UTC', '[)')
                       ) AS covering_key,
                       min(p.department_id) FILTER (WHERE p.valid_from IS NOT NULL
                           AND e.admission_date IS NOT NULL AND
                           tstzrange(p.valid_from, p.valid_to, '[)') @>
                           tstzrange(e.admission_date::timestamp AT TIME ZONE 'UTC',
                               (e.admission_date + 1)::timestamp AT TIME ZONE 'UTC', '[)')
                       ) AS covering_department
                FROM reporting.dim_provider p WHERE p.provider_id = e.provider_id
            ) h
        ), checked AS (
            SELECT *,
                   CASE WHEN matched_source_provider IS NOT NULL
                             AND intersecting_versions = 1 AND day_end <= snapshot_at
                             AND covering_department IS NOT NULL
                             AND (department_id IS NULL OR department_id = covering_department)
                        THEN covering_key END AS supported_key,
                   CASE WHEN matched_source_provider IS NULL THEN 'missing_source_provider_id'
                        WHEN history_count = 0 THEN 'no_provider_history_record'
                        WHEN admission_date < (first_observed AT TIME ZONE 'UTC')::date
                            THEN 'encounter_predates_first_observed_version'
                        ELSE 'no_valid_version_covers_encounter_date' END AS unresolved_reason
            FROM inspected
        )
        SELECT count(*) FILTER (WHERE provider_key IS DISTINCT FROM supported_key) = 0,
               count(*) FILTER (WHERE provider_key IS NULL AND unresolved_reason = 'missing_source_provider_id'),
               count(*) FILTER (WHERE provider_key IS NULL AND unresolved_reason = 'no_provider_history_record'),
               count(*) FILTER (WHERE provider_key IS NULL AND unresolved_reason = 'encounter_predates_first_observed_version'),
               count(*) FILTER (WHERE provider_key IS NULL AND unresolved_reason = 'no_valid_version_covers_encounter_date')
        FROM checked
    """)
    valid, *counts = cur.fetchone()
    if valid is not True:
        raise RefreshError("provider_encounter_mapping")
    # Priority order makes the four counts disjoint and exhaustive for NULL keys.
    # Missing source ID includes NULL IDs and IDs absent from stg_providers.
    # The final category includes gaps, missing dates, ambiguous/partial days,
    # department conflicts/unknown assignments and dates beyond the snapshot.
    reasons = ("missing_source_provider_id", "no_provider_history_record",
               "encounter_predates_first_observed_version", "no_valid_version_covers_encounter_date")
    for reason, count in zip(reasons, counts):
        logger.info("provider_mapping unresolved_reason=%s count=%d", reason, count)


def extract(source, target, batch_size, logger, *, on_table=None):
    counts = {}
    for table, projection in SOURCE_TABLES.items():
        columns = sql.SQL(", ").join(map(sql.Identifier, projection.split()))
        select = sql.SQL("SELECT {} FROM clinical.{}").format(columns, sql.Identifier(table))
        insert = sql.SQL("INSERT INTO pg_temp.{} ({}) VALUES %s").format(
            sql.Identifier("stg_" + table), columns).as_string(target)
        count = 0
        with source.cursor(name="extract_" + table) as cursor:
            cursor.itersize = batch_size
            cursor.execute(select)
            while rows := cursor.fetchmany(batch_size):
                execute_values(target, insert, rows, page_size=min(batch_size, 1000))
                count += len(rows)
        require(target, "extraction_count_" + table,
                sql.SQL("SELECT count(*) = %s FROM pg_temp.{}").format(
                    sql.Identifier("stg_" + table)), (count,))
        counts[table] = count
        if on_table is not None:
            on_table(table, count)
        target.execute(sql.SQL("ANALYZE pg_temp.{}").format(sql.Identifier("stg_" + table)))
        logger.info("extracted table=%s rows=%d", table, count)
    return counts


def validate(cur, logger):
    for table, natural, source in (
        ("dim_patient", "patient_id", "SELECT patient_id FROM pg_temp.stg_patients"),
        ("dim_specialty", "specialty_id", "SELECT specialty_id FROM pg_temp.stg_specialties"),
        ("dim_visit_type", "visit_type", "SELECT DISTINCT visit_type FROM pg_temp.stg_encounters WHERE btrim(visit_type) <> ''"),
    ):
        require(cur, "source_members_" + table, f"""
            SELECT NOT EXISTS (({source}) EXCEPT SELECT {natural} FROM reporting.{table})
        """)
    require(cur, "calendar_keys", """
        SELECT NOT EXISTS (SELECT 1 FROM reporting.dim_date
            WHERE (date_key = 0 AND full_date IS NOT NULL)
               OR (date_key <> 0 AND (full_date IS NULL OR date_key <> to_char(full_date, 'YYYYMMDD')::integer)))
    """)
    # Complete natural-key sets and preserved identifiers, not just row totals.
    same_rows(cur, "encounter_count_and_identifiers", """
        SELECT encounter_id, source_patient_id, source_provider_id,
               source_specialty_id, recorded_department_id, admission_source,
               discharge_disposition FROM reporting.fact_encounter
    """, """
        SELECT encounter_id, patient_id, provider_id, specialty_id, department_id,
               admission_source, discharge_disposition FROM pg_temp.stg_encounters
    """)
    same_rows(cur, "billing_count_values_and_dates", """
        SELECT b.billing_id, b.source_encounter_id, e.encounter_id, b.charge_amount,
               b.paid_amount, b.payer_type, b.payment_status, d.full_date
        FROM reporting.fact_billing b
        LEFT JOIN reporting.fact_encounter e USING (encounter_key)
        JOIN reporting.dim_date d ON d.date_key = b.billing_date_key
    """, """
        SELECT b.billing_id, b.encounter_id, e.encounter_id, b.charge_amount,
               b.paid_amount, b.payer_type, b.payment_status, b.billed_at
        FROM pg_temp.stg_billing b LEFT JOIN pg_temp.stg_encounters e USING (encounter_id)
    """)
    same_rows(cur, "encounter_dimension_mapping", """
        SELECT f.encounter_id, p.patient_id, s.specialty_id, v.visit_type,
               a.full_date, d.full_date FROM reporting.fact_encounter f
        LEFT JOIN reporting.dim_patient p USING (patient_key)
        JOIN reporting.dim_specialty s USING (specialty_key)
        JOIN reporting.dim_visit_type v USING (visit_type_key)
        JOIN reporting.dim_date a ON a.date_key = f.admission_date_key
        JOIN reporting.dim_date d ON d.date_key = f.discharge_date_key
    """, """
        SELECT e.encounter_id, p.patient_id, s.specialty_id,
               CASE WHEN btrim(e.visit_type) <> '' THEN e.visit_type END,
               e.admission_date, e.discharge_date FROM pg_temp.stg_encounters e
        LEFT JOIN pg_temp.stg_patients p USING (patient_id)
        LEFT JOIN pg_temp.stg_specialties s USING (specialty_id)
    """)
    require(cur, "billing_specialty_mapping", """
        SELECT NOT EXISTS (
            SELECT 1 FROM reporting.fact_billing b
            LEFT JOIN reporting.fact_encounter e USING (encounter_key)
            WHERE b.specialty_key IS DISTINCT FROM coalesce(e.specialty_key, 0)
        )
    """)
    for table, (key, natural) in DIMENSIONS.items():
        require(cur, "stable_keys_" + table, sql.SQL("""
            SELECT NOT EXISTS (
                SELECT 1 FROM pg_temp.{before} old LEFT JOIN reporting.{table} new
                  ON new.{key} = old.{key}
                WHERE new.{key} IS NULL OR new.{natural} IS DISTINCT FROM old.{natural}
            )
        """).format(before=sql.Identifier("before_" + table), table=sql.Identifier(table),
                    key=sql.Identifier(key), natural=sql.Identifier(natural)))
    for kind in ("encounter", "billing"):
        require(cur, "stable_keys_fact_" + kind, f"""
            SELECT NOT EXISTS (
                SELECT 1 FROM pg_temp.old_{kind}_keys old
                JOIN reporting.fact_{kind} new USING ({kind}_id)
                WHERE old.{kind}_key IS DISTINCT FROM new.{kind}_key
            )
        """)
    for kind, code, description in (("diagnosis", "icd10_code", "icd10_description"),
                                    ("procedure", "cpt_code", "cpt_description")):
        source_table = "diagnoses" if kind == "diagnosis" else "procedures"
        same_rows(cur, "bridge_integrity_" + kind, f"""
            SELECT f.encounter_id, d.{code} FROM reporting.bridge_encounter_{kind} b
            JOIN reporting.fact_encounter f USING (encounter_key)
            JOIN reporting.dim_{kind} d USING ({kind}_key)
        """, f"""
            SELECT DISTINCT c.encounter_id, c.{code} FROM pg_temp.stg_{source_table} c
            JOIN pg_temp.stg_encounters e USING (encounter_id) WHERE btrim(c.{code}) <> ''
        """)
        same_rows(cur, "code_dimension_mapping_" + kind, f"""
            SELECT d.{code}, d.{description} FROM reporting.dim_{kind} d
            WHERE EXISTS (SELECT 1 FROM pg_temp.stg_{source_table} s WHERE s.{code} = d.{code})
        """, f"SELECT code, description FROM pg_temp.{kind}_labels")
    validate_provider(cur)
    require(cur, "provider_version_creation", """
        SELECT NOT EXISTS (
            SELECT 1 FROM pg_temp.before_dim_provider b
            JOIN pg_temp.stg_providers s USING (provider_id)
            JOIN reporting.dim_provider p ON p.provider_id = s.provider_id AND p.is_current
            WHERE b.is_current AND (
                (b.department_id IS NOT DISTINCT FROM s.department_id AND p.provider_key <> b.provider_key)
                OR (b.department_id IS DISTINCT FROM s.department_id AND (
                    p.provider_key = b.provider_key OR p.valid_from <> (SELECT snapshot_at FROM pg_temp.refresh_context)
                ))
            )
        ) AND NOT EXISTS (
            SELECT 1 FROM pg_temp.before_dim_provider b
            JOIN pg_temp.stg_providers s USING (provider_id)
            JOIN reporting.dim_provider p ON p.provider_key = b.provider_key
            WHERE b.is_current AND b.department_id IS DISTINCT FROM s.department_id
              AND (p.is_current IS DISTINCT FROM false
                   OR p.valid_to IS DISTINCT FROM (SELECT snapshot_at FROM pg_temp.refresh_context))
        ) AND NOT EXISTS (
            SELECT 1 FROM reporting.dim_provider p
            WHERE NOT EXISTS (SELECT 1 FROM pg_temp.before_dim_provider b WHERE b.provider_key = p.provider_key)
              AND (p.valid_from <> (SELECT snapshot_at FROM pg_temp.refresh_context)
                   OR NOT p.is_current
                   OR NOT EXISTS (SELECT 1 FROM pg_temp.stg_providers s WHERE s.provider_id = p.provider_id))
        )
    """)
    require(cur, "provider_history_preserved", """
        SELECT NOT EXISTS (
            SELECT 1 FROM pg_temp.before_dim_provider b
            LEFT JOIN reporting.dim_provider p USING (provider_key)
            WHERE p.provider_key IS NULL OR p.provider_id IS DISTINCT FROM b.provider_id
               OR p.valid_from IS DISTINCT FROM b.valid_from
               OR p.department_id IS DISTINCT FROM b.department_id
               OR (NOT b.is_current AND to_jsonb(p) IS DISTINCT FROM to_jsonb(b))
        )
    """)
    same_rows(cur, "provider_current_mapping", """
        SELECT p.provider_id, p.full_name, p.npi, p.active, p.hired_at,
               p.department_id, p.department_name, p.hospital_id, p.hospital_name
        FROM reporting.dim_provider p JOIN pg_temp.stg_providers s USING (provider_id)
        WHERE p.is_current
    """, """
        SELECT p.provider_id, p.full_name, p.npi, p.active, p.hired_at,
               p.department_id, d.department_name, d.hospital_id, d.hospital_name
        FROM pg_temp.stg_providers p LEFT JOIN pg_temp.stg_departments d USING (department_id)
    """)
    validate_provider_mappings(cur, logger)
    # Independent source-based reconciliation queries, not sums of the summaries.
    for name in ("activity", "combinations", "readmission", "revenue"):
        table = {"activity": "agg_monthly_specialty_activity",
                 "combinations": "agg_diagnosis_procedure",
                 "readmission": "agg_specialty_readmission",
                 "revenue": "agg_monthly_specialty_revenue"}[name]
        same_rows(cur, "summary_" + name, f"SELECT * FROM reporting.{table}",
                  f"SELECT * FROM pg_temp.expected_{name}")
    same_rows(cur, "readmission_encounter_outcomes", """
        SELECT encounter_id, readmission_eligible, readmitted_within_30_days
        FROM reporting.fact_encounter
    """, "SELECT encounter_id, eligible, readmitted FROM pg_temp.expected_readmission_outcomes")
    same_rows(cur, "billing_reconciliation", """
        SELECT count(*), sum(charge_amount), sum(paid_amount),
               count(*) FILTER (WHERE charge_amount IS NULL),
               count(*) FILTER (WHERE paid_amount IS NULL),
               count(*) FILTER (WHERE charge_amount < 0)
        FROM reporting.fact_billing
    """, """
        SELECT count(*), sum(charge_amount), sum(paid_amount),
               count(*) FILTER (WHERE charge_amount IS NULL),
               count(*) FILTER (WHERE paid_amount IS NULL),
               count(*) FILTER (WHERE charge_amount < 0)
        FROM pg_temp.stg_billing
    """)
    logger.info("validation passed: counts mappings bridges billing summaries provider_history stable_keys")


def verify_idempotency(cur, transform_sql, logger):
    # PostgreSQL holds comparison data; Python memory stays bounded.
    for table in DATA_TABLES:
        cur.execute(sql.SQL("CREATE TEMP TABLE {} ON COMMIT DROP AS SELECT * FROM reporting.{}")
                    .format(sql.Identifier("repeat_" + table), sql.Identifier(table)))
    cur.execute(transform_sql)
    for table in DATA_TABLES:
        same_rows(cur, "idempotency_" + table, f"SELECT * FROM reporting.{table}",
                  f"SELECT * FROM pg_temp.repeat_{table}")
    logger.info("idempotency passed: exact comparison of all 15 data tables")


def run(args, logger):
    source = target = monitoring = None
    run_id = str(uuid.uuid4())
    monitoring_started = False
    commit_attempted = False
    outcome = None
    snapshot_at = None
    counts = {}
    phase = "configuration"
    started = time.monotonic()
    try:
        validate_database_pair(args.source_db, args.destination_db)
        credentials = read_credentials()
        staging_sql = (SQL_DIR / "create_staging_tables.sql").read_text(encoding="utf-8")
        transform_sql = (SQL_DIR / "transform_and_load.sql").read_text(encoding="utf-8")
        phase = "monitoring_initialization"
        monitoring = open_monitoring(args.source_db, args.destination_db, credentials, logger)
        record_run_start(monitoring, run_id, args.source_db, args.destination_db)
        monitoring_started = True
        logger.info("RUNNING run_id=%s", run_id)
        phase = "reporting_lock"
        target = connect(args.destination_db, credentials)
        with target.cursor() as cur:
            require(cur, "target_database", "SELECT current_database() = %s",
                    (args.destination_db,))
            cur.execute("SELECT pg_try_advisory_xact_lock(%s, %s)", REFRESH_LOCK)
            if not cur.fetchone()[0]:
                target.rollback()
                outcome = "skipped"
                update_run(monitoring, run_id, snapshot_at, counts, status="skipped",
                           started=started, skip_reason="refresh_lock_held")
                logger.info("SKIPPED reason=refresh_lock_held run_id=%s", run_id)
                print("Refresh skipped: another refresh holds the lock.")
                return 0
            logger.info("START lock_acquired idempotency=%s", args.verify_idempotency)
            validate_provider(cur)  # Reject corrupt history before changing it.
            save_existing_dimensions(cur)
            cur.execute(staging_sql)
            phase = "source_snapshot"
            source = connect(args.source_db, credentials, source=True)
            with source.cursor() as source_cur:
                # The first source SELECT establishes the MVCC snapshot and
                # records its observation time in the same statement.
                source_cur.execute("""
                    SELECT current_database() = %s
                       AND current_setting('transaction_read_only') = 'on'
                       AND current_setting('transaction_isolation') = 'repeatable read',
                           clock_timestamp(), pg_current_snapshot()
                """, (args.source_db,))
                transaction_ok, observed_snapshot_at, _ = source_cur.fetchone()
                if transaction_ok is not True:
                    raise RefreshError("source_transaction")
                snapshot_at = observed_snapshot_at
            phase = "monitoring_snapshot"
            update_run(monitoring, run_id, snapshot_at, counts)
            phase = "source_snapshot"
            cur.execute("INSERT INTO pg_temp.refresh_context VALUES (%s)", (snapshot_at,))
            require(cur, "snapshot_monotonicity", """
                SELECT NOT EXISTS (SELECT 1 FROM reporting.publication_metadata
                                   WHERE source_snapshot_at >= %s)
                   AND NOT EXISTS (SELECT 1 FROM reporting.dim_provider WHERE valid_from >= %s)
            """, (snapshot_at, snapshot_at))
            phase = "extraction"

            def record_table(table, count):
                nonlocal phase
                counts[table] = count
                phase = "monitoring_extraction"
                update_run(monitoring, run_id, snapshot_at, counts)
                phase = "extraction"

            extract(source, cur, args.batch_size, logger, on_table=record_table)
            source.rollback()  # No source writes; release snapshot promptly.
            source.close()
            source = None
            phase = "transformation"
            cur.execute(transform_sql)
            phase = "validation"
            validate(cur, logger)
            if args.verify_idempotency:
                phase = "idempotency"
                verify_idempotency(cur, transform_sql, logger)
                validate(cur, logger)
            cur.execute("SELECT metric, issue_count FROM pg_temp.refresh_quality ORDER BY metric")
            for metric, count in cur.fetchall():
                logger.info("quality metric=%s count=%d", metric, count)
            phase = "publication_metadata"
            cur.execute("""
                INSERT INTO reporting.publication_metadata
                    (metadata_id, last_successful_refresh_at, source_snapshot_at)
                VALUES (1, clock_timestamp(), %s)
                ON CONFLICT (metadata_id) DO UPDATE SET
                    last_successful_refresh_at = EXCLUDED.last_successful_refresh_at,
                    source_snapshot_at = EXCLUDED.source_snapshot_at
            """, (snapshot_at,))
            phase = "publication_commit"
            commit_attempted = True
            target.commit()
            outcome = "succeeded"
        phase = "monitoring_success"
        update_run(monitoring, run_id, snapshot_at, counts, status="succeeded", started=started)
        logger.info("SUCCESS elapsed_seconds=%.3f", time.monotonic() - started)
        print("Refresh committed; validations passed. See logs/refresh.log.")
        return 0
    except (Exception, KeyboardInterrupt) as error:
        # Never log exception strings/tracebacks: driver diagnostics can contain
        # SQL values, patient identifiers, passwords, or connection information.
        label, state = sanitized_failure(error)
        if outcome in ("succeeded", "skipped"):
            # Never rollback or relabel a completed publication/skip when only
            # monitoring (or cursor cleanup) failed. A running history row and
            # this run_id flag the discrepancy; publication_metadata is the
            # authority for reconciling a committed publication.
            logger.error("monitoring_update_failed outcome=%s run_id=%s check=%s sqlstate=%s; "
                         "reconcile_publication_metadata", outcome, run_id, label, state or "none")
            print("Refresh " + outcome + "; monitoring needs reconciliation. See logs/refresh.log.")
            return 0
        status = "outcome_unknown" if commit_attempted else "failed"
        logger.error("%s phase=%s check=%s sqlstate=%s elapsed_seconds=%.3f run_id=%s",
                     status.upper(), phase, label, state or "none",
                     time.monotonic() - started, run_id)
        if target is not None and not commit_attempted:
            try:
                target.rollback()
            except (Exception, KeyboardInterrupt):
                logger.error("rollback_connection_unavailable")
        if monitoring_started:
            try:
                update_run(monitoring, run_id, snapshot_at, counts, status=status, started=started,
                           failure_phase=phase, error_summary=label, sqlstate=state)
            except (Exception, KeyboardInterrupt):
                logger.error("monitoring_update_failed outcome=%s run_id=%s; "
                             "reconcile_publication_metadata", status, run_id)
        # A lost COMMIT acknowledgement has an uncertain outcome; do not claim
        # rollback in that case. Publication metadata can resolve it on inspection.
        message = ("Refresh publication outcome is unknown; check publication metadata and logs/refresh.log."
                   if commit_attempted else
                   "Refresh failed; no reporting publication. See logs/refresh.log.")
        print(message, file=sys.stderr)
        return 130 if isinstance(error, KeyboardInterrupt) else 1
    finally:
        for connection in (source, target, monitoring):
            close_connection(connection, logger)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-db", default="healthtech",
                        help="Source database in an approved source/destination pair")
    parser.add_argument("--destination-db", default="healthtech_reporting",
                        help="Reporting database paired with --source-db")
    parser.add_argument("--batch-size", type=int, default=5000,
                        help="Source records per fetch (1..50000; default 5000)")
    parser.add_argument("--verify-idempotency", action="store_true",
                        help="Repeat the staged load and compare all data tables before commit")
    args = parser.parse_args()
    if not 1 <= args.batch_size <= 50000:
        parser.error("--batch-size must be between 1 and 50000")
    try:
        validate_database_pair(args.source_db, args.destination_db)
    except RefreshError:
        parser.error("unapproved source/destination database pair")
    (ROOT / "logs").mkdir(exist_ok=True)
    handler = logging.FileHandler(ROOT / "logs" / "refresh.log", encoding="utf-8")
    formatter = logging.Formatter("%(asctime)sZ %(levelname)s %(message)s")
    formatter.converter = time.gmtime
    handler.setFormatter(formatter)
    logger = logging.getLogger("de04.refresh")
    logger.setLevel(logging.INFO)
    logger.addHandler(handler)
    return run(args, logger)


if __name__ == "__main__":
    sys.exit(main())
