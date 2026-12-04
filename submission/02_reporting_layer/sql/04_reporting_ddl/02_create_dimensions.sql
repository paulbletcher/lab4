-- DE04 Phase 4.2: Create the seven approved reporting dimensions only.
-- References: reporting_model.md, dimension_design.md, provider_history_design.md.
-- Run with PostgreSQL 16 psql connected to an approved reporting database.
-- Use -X -f, or \i from psql; do not paste as individual commands.
-- Run outside an existing transaction; this script manages its own transaction.
-- No data is inserted, including unknown members or provider history.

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

-- Create the dimensions atomically; an error stops execution before COMMIT.
BEGIN;

-- Documentation does not specify identity/sequence allocation for surrogate
-- keys, so no automatic key generators or defaults are introduced here.
-- Primary keys imply NOT NULL. full_date must allow the unknown date's NULL,
-- and valid_to must allow NULL for current provider versions. Other non-key
-- nullability is not explicitly specified; no extra NOT NULL rules are added.
-- Natural-key uniqueness, provider temporal integrity and additional indexes
-- are deferred to Phase 4.7. Existing objects are preserved by IF NOT EXISTS;
-- it does not validate or repair their column definitions or constraints.

-- Conformed calendar dimension: one row per calendar date, plus an unknown.
-- Shared admission, discharge and billing roles use this same dimension.
-- Actual date keys use YYYYMMDD; key 0 is reserved for the unknown date,
-- whose full_date is NULL. No unknown row is inserted in this phase.
CREATE TABLE IF NOT EXISTS reporting.dim_date (
    date_key   integer PRIMARY KEY,
    full_date  date,
    day        smallint,
    day_name   text,
    month      smallint,
    month_name text,
    quarter    smallint,
    year       smallint
);

-- Conformed specialty dimension: one row per source specialty, plus an unknown.
-- Shared encounter and billing reporting uses specialty_key; reserve key 0
-- for missing or unmatched specialties without dropping their fact records.
CREATE TABLE IF NOT EXISTS reporting.dim_specialty (
    specialty_key  integer PRIMARY KEY,
    specialty_id   integer,
    specialty_name text
);

-- Patient dimension: one row per source patient, containing identifiers only.
-- No artificial patient member is introduced; unmatched patients will use
-- NULL patient keys in the encounter fact while retaining source traceability.
CREATE TABLE IF NOT EXISTS reporting.dim_patient (
    patient_key bigint PRIMARY KEY,
    patient_id  integer
);

-- Provider dimension: one row per observed department assignment version.
-- A separate surrogate key identifies each version; department and hospital
-- descriptions remain denormalized. Historical versions must be retained.
-- Validity is half-open: valid_from <= observation_time < valid_to;
-- NULL valid_to represents the open end of a current version.
-- ETL must supply source snapshot observation times, never invented dates or
-- defaults based on hired_at, encounter dates or the DDL execution time.
-- Unresolved historical provider mappings will use NULL encounter fact keys.
-- Single-current-version, interval and indicator enforcement is Phase 4.7.
CREATE TABLE IF NOT EXISTS reporting.dim_provider (
    provider_key    bigint PRIMARY KEY,
    provider_id     integer,
    full_name       text,
    npi             text,
    active          boolean,
    hired_at        date,
    department_id   integer,
    department_name text,
    hospital_id     integer,
    hospital_name   text,
    valid_from      timestamptz,
    valid_to        timestamptz,
    is_current      boolean
);

-- Visit-type dimension: one row per recorded category, plus an unknown.
-- Missing categories use the unknown member; unexpected values remain
-- distinguishable from outpatient, inpatient and emergency categories.
-- The unknown member's key is not specified, so none is assigned here.
CREATE TABLE IF NOT EXISTS reporting.dim_visit_type (
    visit_type_key     integer PRIMARY KEY,
    visit_type         text,
    standardized_label text
);

-- Diagnosis dimension: one row per distinct usable recorded diagnosis code.
-- Preserve original codes and unverified punctuation variants; conflicting
-- descriptions require quality evidence rather than an arbitrary label.
CREATE TABLE IF NOT EXISTS reporting.dim_diagnosis (
    diagnosis_key     integer PRIMARY KEY,
    icd10_code        text,
    icd10_description text
);

-- Procedure dimension: one row per distinct usable recorded procedure code.
-- Preserve original codes and handle description conflicts consistently with
-- the diagnosis dimension; do not assume unverified clinical equivalence.
CREATE TABLE IF NOT EXISTS reporting.dim_procedure (
    procedure_key   integer PRIMARY KEY,
    cpt_code        text,
    cpt_description text
);

-- Verify each expected table, including a false result for any missing table.
-- relkind excludes views, sequences and other objects with matching names.
\echo 'Verification: active database (approved reporting destination)'
SELECT current_database() AS active_database;

\echo 'Verification: seven reporting dimension tables (all should show t)'
WITH expected_tables (table_name) AS (
    VALUES ('dim_date'),
           ('dim_specialty'),
           ('dim_patient'),
           ('dim_provider'),
           ('dim_visit_type'),
           ('dim_diagnosis'),
           ('dim_procedure')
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
