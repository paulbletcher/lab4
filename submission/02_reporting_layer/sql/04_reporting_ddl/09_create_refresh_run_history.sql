-- DE04 Phase 9: Independently committed refresh monitoring, PostgreSQL 16.
-- Apply this new DDL before rerunning 08_validate_reporting_structure.sql.
-- Run with psql -X -f in a fresh session; do not use --single-transaction.
-- Deliberately no IF NOT EXISTS: an existing/conflicting object aborts this
-- transaction instead of being silently accepted, replaced or repaired.
-- No original reporting table or clinical object is changed.

\set ON_ERROR_STOP on
\set AUTOCOMMIT on
\pset format aligned
\pset tuples_only off
\pset pager off

BEGIN;
SET LOCAL search_path TO pg_catalog;

DO $guard$
BEGIN
    IF current_database() NOT IN ('healthtech_reporting', 'healthtech_reporting_4', 'healthtech_reporting_12') THEN
        RAISE EXCEPTION 'Expected an approved reporting database.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'reporting') THEN
        RAISE EXCEPTION 'The reporting schema is missing. Complete Phase 4.1 first.';
    END IF;
END;
$guard$;

-- History is deliberately outside the publication transaction. No foreign key
-- to publication_metadata: failures/skips must survive publication rollback.
-- JSON counts are completed, staging-verified source tables, never target rows.
CREATE TABLE reporting.refresh_run_history (
    run_id uuid PRIMARY KEY,
    source_database text NOT NULL,
    destination_database text NOT NULL,
    started_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    finished_at timestamptz,
    status text NOT NULL,
    source_snapshot_at timestamptz,
    records_processed bigint NOT NULL DEFAULT 0,
    source_row_counts jsonb NOT NULL DEFAULT '{}'::jsonb,
    duration_ms bigint,
    failure_phase text,
    error_summary text,
    sqlstate char(5),
    skip_reason text,
    CONSTRAINT ck_refresh_history_status CHECK (
        status IN ('running', 'succeeded', 'failed', 'skipped', 'outcome_unknown')),
    CONSTRAINT ck_refresh_history_records CHECK (records_processed >= 0),
    CONSTRAINT ck_refresh_history_counts CHECK (jsonb_typeof(source_row_counts) = 'object'),
    CONSTRAINT ck_refresh_history_duration CHECK (duration_ms >= 0),
    CONSTRAINT ck_refresh_history_lifecycle CHECK (
        (status = 'running' AND finished_at IS NULL AND duration_ms IS NULL)
        OR (status <> 'running' AND finished_at IS NOT NULL AND duration_ms IS NOT NULL)),
    CONSTRAINT ck_refresh_history_success CHECK (
        status <> 'succeeded' OR source_snapshot_at IS NOT NULL),
    CONSTRAINT ck_refresh_history_skip CHECK (
        status <> 'skipped' OR skip_reason IS NOT NULL),
    CONSTRAINT ck_refresh_history_failure CHECK (
        status NOT IN ('failed', 'outcome_unknown') OR failure_phase IS NOT NULL)
);

CREATE INDEX idx_refresh_history_started
    ON reporting.refresh_run_history (started_at DESC);
CREATE INDEX idx_refresh_history_snapshot
    ON reporting.refresh_run_history (source_snapshot_at)
    WHERE source_snapshot_at IS NOT NULL;
CREATE INDEX idx_refresh_history_running
    ON reporting.refresh_run_history (started_at)
    WHERE status = 'running';

\echo 'Verification: new monitoring table; 14 ordered columns and their defaults.'
SELECT current_database() AS active_database;
SELECT ordinal_position, column_name, data_type, is_nullable, column_default
FROM information_schema.columns
WHERE table_schema = 'reporting' AND table_name = 'refresh_run_history'
ORDER BY ordinal_position;

\echo 'Verification: one primary key and eight named CHECK constraints.'
SELECT conname, contype, convalidated, pg_get_constraintdef(oid) AS definition
FROM pg_constraint
WHERE conrelid = 'reporting.refresh_run_history'::regclass
ORDER BY conname;

\echo 'Verification: primary-key backing index and three monitoring indexes.'
SELECT c.relname AS index_name, i.indisvalid, i.indisready,
       pg_get_indexdef(i.indexrelid) AS definition
FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
WHERE i.indrelid = 'reporting.refresh_run_history'::regclass
ORDER BY c.relname;

COMMIT;
-- Full independent verification, including the unchanged original 16 tables,
-- is provided by 08_validate_reporting_structure.sql. This file installs no
-- scheduler, stale-run reconciliation or retention policy.
