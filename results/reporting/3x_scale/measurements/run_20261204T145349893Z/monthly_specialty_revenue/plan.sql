\timing off
BEGIN TRANSACTION READ ONLY;
DO $guard$
BEGIN
  IF current_database() <> 'healthtech_reporting_12' THEN RAISE EXCEPTION 'Wrong benchmark target'; END IF;
  IF EXISTS (SELECT 1 FROM pg_stat_activity WHERE pid <> pg_backend_pid()
      AND backend_type='client backend' AND (state IS DISTINCT FROM 'idle' OR xact_start IS NOT NULL))
  THEN RAISE EXCEPTION 'Competing client workload'; END IF;
END
$guard$;
\o
\set ON_ERROR_STOP off
\timing off
EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)
-- DE04 Phase 6.2: Monthly specialty billed charges and recorded payments.
-- Grain: one row per billed_at month and encounter specialty.
-- Select separate stored totals unchanged, preserving negatives and NULLs.
-- Dimension primary-key joins avoid billing fan-out and retain unknowns;
-- orphan bills remain included in the unknown specialty group.
SELECT
    d.full_date AS billing_month,
    a.specialty_key,
    s.specialty_id,
    s.specialty_name,
    a.billing_record_count,
    a.total_charges,
    a.total_paid
FROM reporting.agg_monthly_specialty_revenue AS a
LEFT JOIN reporting.dim_date AS d
    ON a.month_key = d.date_key
LEFT JOIN reporting.dim_specialty AS s
    ON a.specialty_key = s.specialty_key
ORDER BY
    billing_month NULLS LAST,
    s.specialty_name NULLS LAST,
    a.specialty_key;

\timing off
\echo __RESULT_plan__ :ERROR :SQLSTATE
\o
COMMIT;
\set ON_ERROR_STOP on
\echo __END_plan__