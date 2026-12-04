-- DE04 Phase 4.1: Create only the reporting database and schema.
-- Use PostgreSQL 16 psql, initially connected to postgres or the selected target.
-- Optional: -v destination_db=healthtech_reporting_4 (or _12).
-- Defaults to healthtech_reporting; only these three destinations are approved.
-- Run with -X -f, or use \i from psql; do not paste as individual commands.
-- Run outside an existing transaction and do not use -1 / --single-transaction.
-- Connection credentials and database/schema ownership use PostgreSQL defaults.

\set ON_ERROR_STOP on
\set AUTOCOMMIT on
\pset format aligned
\pset tuples_only off
\pset pager off

\if :{?destination_db}
\else
    \set destination_db healthtech_reporting
\endif

-- Quoted SQL literals prevent variable injection. Check before CREATE or connect.
SELECT :'destination_db' IN
           ('healthtech_reporting', 'healthtech_reporting_4', 'healthtech_reporting_12')
   AND current_database() IN ('postgres', :'destination_db') AS target_ok
\gset
\if :target_ok
\else
    \echo 'FAIL: unapproved destination or unexpected starting database.'
    SELECT 1 / 0 AS invalid_reporting_destination;
\endif

-- Return one CREATE DATABASE statement only when the database is absent.
-- \gexec executes the returned statement separately, outside a DO block or
-- explicit transaction. If the database exists, no statement is returned.
\echo 'Ensuring the selected reporting database exists...'
SELECT format('CREATE DATABASE %I', :'destination_db')
WHERE NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_database
    WHERE datname = :'destination_db'
)
\gexec

-- Reuse the existing connection's user, host and port; change only the database.
-- ON_ERROR_STOP terminates this script if the connection attempt fails.
\connect :destination_db

-- Verify the actual server-side database before creating the reporting schema.
SELECT current_database() = :'destination_db' AS connected_target_ok
\gset
\if :connected_target_ok
\else
    \echo 'FAIL: connected database does not match the selected destination.'
    SELECT 1 / 0 AS wrong_reporting_database;
\endif

-- Preserve an existing schema and its owner; create no reporting tables.
CREATE SCHEMA IF NOT EXISTS reporting;

-- Display explicit labels and Boolean existence checks for terminal review.
\echo 'Verification: active database (expected' :destination_db ')'
SELECT current_database() AS active_database;

\echo 'Verification: reporting database exists (expected t)'
SELECT :'destination_db' AS database_name,
       EXISTS (
           SELECT 1
           FROM pg_catalog.pg_database
           WHERE datname = :'destination_db'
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
