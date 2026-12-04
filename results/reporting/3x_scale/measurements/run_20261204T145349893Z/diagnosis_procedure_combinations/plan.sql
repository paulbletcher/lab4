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
-- DE04 Phase 6.2: Network-wide diagnosis-procedure combinations.
-- Grain: one row per distinct diagnosis-procedure code pair.
-- Phase 5 counts each pair once per encounter, including primary and
-- secondary diagnoses. Dimension primary-key joins preserve that count.
SELECT
    d.icd10_code,
    d.icd10_description,
    p.cpt_code,
    p.cpt_description,
    a.encounter_count
FROM reporting.agg_diagnosis_procedure AS a
LEFT JOIN reporting.dim_diagnosis AS d
    ON a.diagnosis_key = d.diagnosis_key
LEFT JOIN reporting.dim_procedure AS p
    ON a.procedure_key = p.procedure_key
ORDER BY
    a.encounter_count DESC NULLS LAST,
    d.icd10_code NULLS LAST,
    p.cpt_code NULLS LAST,
    a.diagnosis_key,
    a.procedure_key;

\timing off
\echo __RESULT_plan__ :ERROR :SQLSTATE
\o
COMMIT;
\set ON_ERROR_STOP on
\echo __END_plan__