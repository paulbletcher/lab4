-- DE04 Phase 6.6 C: stored reporting flags for exact per-index comparison.
-- Database: healthtech_reporting. MEMORY-ONLY rows, aggregate exports only.
-- NULL readmission outcomes must remain distinct from false outcomes.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;

SELECT encounter_id, readmission_eligible, readmitted_within_30_days
FROM reporting.fact_encounter ORDER BY encounter_id;

COMMIT;
