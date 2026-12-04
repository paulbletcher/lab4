-- DE04 Phase 4.6: Create only the reporting publication metadata table.
-- References: reporting_model.md, refresh_design.md, architecture_overview.md.
-- Run with PostgreSQL 16 psql connected to an approved reporting database.
-- Use -X -f, or \i from psql; do not paste as individual commands.
-- Run outside an existing transaction; this script manages its own transaction.

\set ON_ERROR_STOP on
\set AUTOCOMMIT on
\pset format aligned
\pset tuples_only off
\pset pager off

-- Reject other databases and require the schema established in Phase 4.1.
DO $guard$
BEGIN
    IF current_database() NOT IN ('healthtech_reporting', 'healthtech_reporting_4', 'healthtech_reporting_12') THEN
        RAISE EXCEPTION
            'Unexpected database: %. Expected an approved reporting database.',
            current_database();
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_catalog.pg_namespace
        WHERE nspname = 'reporting'
    ) THEN
        RAISE EXCEPTION
            'The reporting schema is missing. Complete Phase 4.1 first.';
    END IF;
END;
$guard$;

-- Create the metadata structure atomically; stop on any error before COMMIT.
BEGIN;

-- Grain: at most one row describing the last successful reporting publication.
-- The primary key and CHECK together permit only the singleton identifier 1.
-- Both timestamps allow NULL and have no automatic defaults.
-- Phase 5 will create the first row on the first successful refresh, then
-- update both timestamps in the same transaction as all published reporting data.
-- source_snapshot_at records the consistent source snapshot used for publication.
-- A failed refresh must roll back metadata changes along with reporting changes.
-- Execution logs and stale-data monitoring remain outside this Phase 4.6 table.
-- IF NOT EXISTS preserves existing objects without validating or repairing them.
CREATE TABLE IF NOT EXISTS reporting.publication_metadata (
    metadata_id                smallint PRIMARY KEY CHECK (metadata_id = 1),
    last_successful_refresh_at timestamptz,
    source_snapshot_at         timestamptz
);

-- No initial metadata row or other reporting data is inserted here.
\echo 'Verification: active database (approved reporting destination)'
SELECT current_database() AS active_database;

\echo 'Verification: publication metadata table exists (expected t)'
SELECT 'reporting' AS schema_name,
       'publication_metadata' AS table_name,
       EXISTS (
           SELECT 1
           FROM pg_catalog.pg_class AS relation
           JOIN pg_catalog.pg_namespace AS namespace
             ON namespace.oid = relation.relnamespace
           WHERE namespace.nspname = 'reporting'
             AND relation.relname = 'publication_metadata'
             AND relation.relkind IN ('r', 'p')
       ) AS table_exists;

-- PostgreSQL displays timestamptz as timestamp with time zone in this view.
-- Expect metadata_id to be non-nullable, both timestamps nullable, and no defaults.
\echo 'Verification: publication metadata columns, types, nullability and defaults'
SELECT ordinal_position,
       column_name,
       data_type,
       is_nullable,
       column_default
FROM information_schema.columns
WHERE table_schema = 'reporting'
  AND table_name = 'publication_metadata'
ORDER BY ordinal_position;

COMMIT;
