-- Caller must supply -v max_age_hours=<positive number>. No business SLA assumed.
\set ON_ERROR_STOP on
\pset pager off
\if :{?max_age_hours}
\else
\echo 'Supply -v max_age_hours=<positive number> agreed by the report owner.'
SELECT 1/0 AS missing_freshness_threshold;
\endif
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL timezone TO 'UTC';
SELECT current_database() IN ('healthtech_reporting','healthtech_reporting_4','healthtech_reporting_12')
       AND :'max_age_hours'::numeric > 0 AS approved \gset
\if :approved
\else
SELECT 1/0 AS invalid_database_or_threshold;
\endif
SELECT p.last_successful_refresh_at, p.source_snapshot_at,
       clock_timestamp() AS checked_at,
       EXTRACT(epoch FROM clock_timestamp() - p.source_snapshot_at)/3600 AS source_age_hours,
       :'max_age_hours'::numeric AS maximum_age_hours,
       CASE WHEN p.source_snapshot_at IS NULL THEN 'NEVER_PUBLISHED'
            WHEN clock_timestamp() - p.source_snapshot_at > :'max_age_hours'::numeric * interval '1 hour'
                 THEN 'STALE' ELSE 'FRESH' END AS freshness
FROM (VALUES (1)) AS seed(id)
LEFT JOIN reporting.publication_metadata p ON p.metadata_id = seed.id;
COMMIT;
