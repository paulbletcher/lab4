\set ON_ERROR_STOP on
\pset pager off
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL timezone TO 'UTC';
SELECT current_database() IN ('healthtech_reporting','healthtech_reporting_4','healthtech_reporting_12') AS approved \gset
\if :approved
\else
SELECT 1/0 AS invalid_reporting_database;
\endif
-- The publication is authoritative, not the most recent attempt.
SELECT p.last_successful_refresh_at, p.source_snapshot_at,
       h.run_id, h.status AS monitoring_status, h.records_processed, h.duration_ms,
       CASE WHEN p.source_snapshot_at IS NULL THEN 'NEVER_PUBLISHED'
            WHEN h.run_id IS NULL THEN 'NO_MATCHING_MONITORING_RECORD'
            WHEN h.status <> 'succeeded' THEN 'MONITORING_STATUS_DISCREPANCY'
            ELSE 'MATCH' END AS reconciliation_status
FROM (VALUES (1)) AS seed(id)
LEFT JOIN reporting.publication_metadata p ON p.metadata_id = seed.id
LEFT JOIN LATERAL (
    SELECT * FROM reporting.refresh_run_history
    WHERE source_snapshot_at = p.source_snapshot_at
      AND destination_database = current_database()
    ORDER BY (status = 'succeeded') DESC, started_at DESC LIMIT 1
) h ON true;
COMMIT;
