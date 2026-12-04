-- DE04 Phase 4.1: Create only the reporting database and schema.
-- Use PostgreSQL 16 psql, initially connected to postgres or healthtech_reporting.
-- Run with -X -f, or use \i from psql; do not paste as individual commands.
-- Run outside an existing transaction and do not use -1 / --single-transaction.
-- Connection credentials and database/schema ownership use PostgreSQL defaults.

\set ON_ERROR_STOP on
\set AUTOCOMMIT on
\pset format aligned
\pset tuples_only off
\pset pager off

-- Reject unexpected starting databases before issuing any DDL.
-- This DO block only validates the connection; database creation is below it.
DO $guard$
BEGIN
    IF current_database() NOT IN ('postgres', 'healthtech_reporting') THEN
        RAISE EXCEPTION
            'Unexpected database: %. Start in postgres or healthtech_reporting.',
            current_database();
    END IF;
END;
$guard$;

-- Return one CREATE DATABASE statement only when the database is absent.
-- \gexec executes the returned statement separately, outside a DO block or
-- explicit transaction. If the database exists, no statement is returned.
\echo 'Ensuring the healthtech_reporting database exists...'
SELECT format('CREATE DATABASE %I', 'healthtech_reporting')
WHERE NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_database
    WHERE datname = 'healthtech_reporting'
)
\gexec

-- Reuse the existing connection's user, host and port; change only the database.
-- ON_ERROR_STOP terminates this script if the connection attempt fails.
\connect healthtech_reporting

-- Verify the actual server-side database before creating the reporting schema.
DO $guard$
BEGIN
    IF current_database() <> 'healthtech_reporting' THEN
        RAISE EXCEPTION
            'Target verification failed: connected to %, expected healthtech_reporting.',
            current_database();
    END IF;
END;
$guard$;

-- Preserve an existing schema and its owner; create no reporting tables.
CREATE SCHEMA IF NOT EXISTS reporting;

-- Display explicit labels and Boolean existence checks for terminal review.
\echo 'Verification: active database (expected healthtech_reporting)'
SELECT current_database() AS active_database;

\echo 'Verification: reporting database exists (expected t)'
SELECT 'healthtech_reporting' AS database_name,
       EXISTS (
           SELECT 1
           FROM pg_catalog.pg_database
           WHERE datname = 'healthtech_reporting'
       ) AS database_exists;

\echo 'Verification: reporting schema exists (expected t) and its owner'
SELECT 'reporting' AS schema_name,
       EXISTS (
           SELECT 1
           FROM pg_catalog.pg_namespace
           WHERE nspname = 'reporting'
       ) AS schema_exists,
       (
           SELECT pg_catalog.pg_get_userbyid(nspowner)
           FROM pg_catalog.pg_namespace
           WHERE nspname = 'reporting'
       ) AS schema_owner;
