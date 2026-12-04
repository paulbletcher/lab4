\set ON_ERROR_STOP on
\pset pager off
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL timezone TO 'UTC';
SELECT current_database() IN ('healthtech_reporting','healthtech_reporting_4','healthtech_reporting_12') AS approved \gset
\if :approved
\else
SELECT 1/0 AS invalid_reporting_database;
\endif
SELECT run_id, source_database, destination_database, started_at, finished_at,
       status, source_snapshot_at, records_processed, source_row_counts,
       duration_ms, failure_phase, error_summary, sqlstate, skip_reason
FROM reporting.refresh_run_history
ORDER BY started_at DESC LIMIT 50;
COMMIT;
