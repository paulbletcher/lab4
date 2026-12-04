-- DE04 Phase 4.5: Create only the four approved reporting summary tables.
-- References: reporting_model.md, reporting_erd.md, business_requirements.md.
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

-- Create all four summaries atomically; an error stops execution before COMMIT.
BEGIN;

-- Primary-key columns are non-nullable; other columns remain nullable.
-- No automatic key generators, defaults or constraints beyond primary keys.
-- Foreign keys and additional indexes remain deferred to Phase 4.7.
-- IF NOT EXISTS preserves existing objects without validating or repairing them.
-- Month keys identify the first calendar day of each reporting month in dim_date.
-- Missing admission or billing dates use the unknown date member (key 0).

-- Activity grain: one row per admission month, specialty and visit type.
-- Count distinct patients only through matched patient keys; distinct counts
-- must not be summed across groups as though they were additive measures.
CREATE TABLE IF NOT EXISTS reporting.agg_monthly_specialty_activity (
    month_key              integer,
    specialty_key          integer,
    visit_type_key         integer,
    encounter_count        bigint,
    distinct_patient_count bigint,
    PRIMARY KEY (month_key, specialty_key, visit_type_key)
);

-- Diagnosis-procedure grain: one row per distinct diagnosis-procedure code pair.
-- Each pair contributes once per encounter, including primary and secondary
-- diagnoses and all usable procedures. Keep financial measures separate.
CREATE TABLE IF NOT EXISTS reporting.agg_diagnosis_procedure (
    diagnosis_key   integer,
    procedure_key   integer,
    encounter_count bigint,
    PRIMARY KEY (diagnosis_key, procedure_key)
);

-- Readmission grain: one row per original discharge specialty.
-- Store the eligible-discharge denominator and readmitted-discharge numerator.
-- Calculate percentages when queried; a zero denominator means an undefined
-- rate (NULL), not zero percent. Do not store a percentage column.
CREATE TABLE IF NOT EXISTS reporting.agg_specialty_readmission (
    specialty_key              integer,
    eligible_discharge_count   bigint,
    readmitted_discharge_count bigint,
    PRIMARY KEY (specialty_key)
);

-- Revenue grain: one row per billing month and specialty.
-- Use billing dates for both billed charges and recorded payments; preserve
-- the two measures separately without deriving cash receipts or outstanding debt.
-- Numeric totals have no imposed precision, scale or default zero values.
-- Missing amounts must not be replaced with zero; missing-amount counts remain
-- available through quality validation rather than additional summary columns.
CREATE TABLE IF NOT EXISTS reporting.agg_monthly_specialty_revenue (
    month_key            integer,
    specialty_key        integer,
    billing_record_count bigint,
    total_charges        numeric,
    total_paid           numeric,
    PRIMARY KEY (month_key, specialty_key)
);

-- Verify all four expected tables; exclude views and other non-table objects.
-- This script creates empty structures only and inserts no reporting data.
\echo 'Verification: active database (approved reporting destination)'
SELECT current_database() AS active_database;

\echo 'Verification: four reporting summary tables (all should show t)'
WITH expected_tables (table_name) AS (
    VALUES ('agg_monthly_specialty_activity'),
           ('agg_diagnosis_procedure'),
           ('agg_specialty_readmission'),
           ('agg_monthly_specialty_revenue')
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
