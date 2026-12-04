-- DE04 Phase 4.4: Create only the two approved reporting bridge tables.
-- References: reporting_model.md, reporting_erd.md, bridge_design.md.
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

-- Create both bridges atomically; an error stops execution before COMMIT.
BEGIN;

-- Composite primary keys prevent duplicate encounter-code associations and
-- make both component columns non-nullable. No separate surrogate keys are used.
-- Foreign keys and additional indexes remain deferred to Phase 4.7.
-- IF NOT EXISTS preserves existing objects without validating or repairing them.

-- Diagnosis bridge grain: one row per distinct encounter-diagnosis code
-- association, covering both primary and secondary diagnoses during loading.
CREATE TABLE IF NOT EXISTS reporting.bridge_encounter_diagnosis (
    encounter_key bigint,
    diagnosis_key integer,
    PRIMARY KEY (encounter_key, diagnosis_key)
);

-- Procedure bridge grain: one row per distinct encounter-procedure code
-- association, independent of diagnosis associations and financial measures.
CREATE TABLE IF NOT EXISTS reporting.bridge_encounter_procedure (
    encounter_key bigint,
    procedure_key integer,
    PRIMARY KEY (encounter_key, procedure_key)
);

-- Future loading must exclude missing codes and unmatched encounter references
-- while retaining data-quality evidence. This script inserts no data.

-- Verify both expected tables; exclude views and other non-table objects.
\echo 'Verification: active database (approved reporting destination)'
SELECT current_database() AS active_database;

\echo 'Verification: both reporting bridge tables (each should show t)'
WITH expected_tables (table_name) AS (
    VALUES ('bridge_encounter_diagnosis'),
           ('bridge_encounter_procedure')
)
SELECT 'reporting' AS schema_name,
       expected.table_name,
       EXISTS (
           SELECT 1
           FROM pg_catalog.pg_class AS relation
           JOIN pg_catalog.pg_namespace AS namespace
             ON namespace.oid = relation.relnamespace
           WHERE namespace.nspname = 'reporting'
             AND relation.relname = expected.table_name
             AND relation.relkind IN ('r', 'p')
       ) AS table_exists
FROM expected_tables AS expected
ORDER BY expected.table_name;

COMMIT;
