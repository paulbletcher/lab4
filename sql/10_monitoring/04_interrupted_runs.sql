-- Caller supplies -v running_age_minutes=<positive operational threshold>.
\set ON_ERROR_STOP on
\pset pager off
\if :{?running_age_minutes}
\else
\echo 'Supply -v running_age_minutes=<positive operational threshold>.'
SELECT 1/0 AS missing_running_threshold;
\endif
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL timezone TO 'UTC';
SELECT current_database() IN ('healthtech_reporting','healthtech_reporting_4','healthtech_reporting_12')
       AND :'running_age_minutes'::numeric > 0 AS approved \gset
\if :approved
\else
SELECT 1/0 AS invalid_database_or_threshold;
\endif
SELECT run_id, started_at, source_snapshot_at, records_processed, source_row_counts,
       EXTRACT(epoch FROM clock_timestamp()-started_at)/60 AS running_minutes,
       'REQUIRES_RECONCILIATION_NOT_PROOF_OF_FAILURE' AS assessment
FROM reporting.refresh_run_history
WHERE status = 'running'
  AND clock_timestamp()-started_at > :'running_age_minutes'::numeric * interval '1 minute'
ORDER BY started_at;
-- Read-only: never relabel a live or interrupted execution automatically.
COMMIT;
