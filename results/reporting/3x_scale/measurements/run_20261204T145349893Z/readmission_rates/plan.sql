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
-- DE04 Phase 6.2: Readmission rates by original discharge specialty.
-- Grain: one row per original discharge specialty, including unknown key 0.
-- Phase 5 assesses valid-patient discharges independently for days 1-30
-- with complete follow-up. A zero denominator gives a NULL percentage.
SELECT
    a.specialty_key,
    s.specialty_id,
    s.specialty_name,
    a.eligible_discharge_count AS eligible_discharges,
    a.readmitted_discharge_count AS readmitted_discharges,
    ROUND(
        100.0 * a.readmitted_discharge_count
        / NULLIF(a.eligible_discharge_count, 0),
        2
    ) AS readmission_rate_pct
FROM reporting.agg_specialty_readmission AS a
LEFT JOIN reporting.dim_specialty AS s
    ON a.specialty_key = s.specialty_key
ORDER BY
    readmission_rate_pct DESC NULLS LAST,
    a.specialty_key;

\timing off
\echo __RESULT_plan__ :ERROR :SQLSTATE
\o
COMMIT;
\set ON_ERROR_STOP on
\echo __END_plan__