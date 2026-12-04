-- DE04 Phase 4.3: Create only the two approved reporting fact tables.
-- References: reporting_model.md, reporting_erd.md, grain_definition.md.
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

-- Create both tables atomically; an error stops execution before COMMIT.
BEGIN;

-- Only primary keys enforce NOT NULL; all other columns remain nullable.
-- No surrogate-key generators or defaults are specified by the approved model.
-- Foreign keys, natural-key uniqueness and additional indexes await Phase 4.7.
-- IF NOT EXISTS preserves existing objects without validating or repairing them.

-- Encounter fact grain: one row per unique source encounter (encounter_id).
-- Preserve source identifiers and the recorded encounter department separately
-- from provider assignment history. Unresolved patient/provider relationships
-- remain NULL without dropping encounters or inventing historical assignments.
-- Readmission outcomes are NULL for ineligible encounters, false for eligible
-- encounters without qualifying returns, and true for qualifying returns.
-- Multiple diagnoses, procedures or billing records must not multiply rows.
CREATE TABLE IF NOT EXISTS reporting.fact_encounter (
    encounter_key            bigint PRIMARY KEY,
    encounter_id             integer,
    source_patient_id        integer,
    source_provider_id       integer,
    source_specialty_id      integer,
    recorded_department_id   integer,
    patient_key              bigint,
    provider_key             bigint,
    specialty_key            integer,
    visit_type_key           integer,
    admission_date_key       integer,
    discharge_date_key       integer,
    admission_source         text,
    discharge_disposition    text,
    readmission_eligible     boolean,
    readmitted_within_30_days boolean
);

-- Billing fact grain: one row per unique source billing record (billing_id).
-- Keep multiple billing records for an encounter as separate fact rows.
-- Preserve orphaned records with NULL encounter_key and retain the original
-- source_encounter_id. Specialty attribution comes from the associated encounter.
-- Keep missing financial amounts NULL, negative charges and overpayments intact.
-- No financial transformations, outstanding-debt derivations or data inserts.
CREATE TABLE IF NOT EXISTS reporting.fact_billing (
    billing_key         bigint PRIMARY KEY,
    billing_id          integer,
    source_encounter_id integer,
    encounter_key       bigint,
    specialty_key       integer,
    billing_date_key    integer,
    charge_amount       numeric(12,2),
    paid_amount         numeric(12,2),
    payer_type          text,
    payment_status      text
);

-- Verify both expected tables; exclude views and other non-table objects.
\echo 'Verification: active database (approved reporting destination)'
SELECT current_database() AS active_database;

\echo 'Verification: both reporting fact tables (each should show t)'
WITH expected_tables (table_name) AS (
    VALUES ('fact_encounter'),
           ('fact_billing')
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
