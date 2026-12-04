-- DE04 Phase 6.6 B: billing multiplicity within valid source encounters.
-- Database: healthtech. MEMORY-ONLY per-encounter rows, aggregate exports only.
-- Orphans and individual amount/ID integrity are covered by completed evidence.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;

SELECT e.encounter_id, COUNT(*) AS billing_record_count,
       COUNT(DISTINCT b.billing_id) AS distinct_billing_record_count
FROM clinical.encounters e JOIN clinical.billing b USING (encounter_id)
GROUP BY e.encounter_id ORDER BY e.encounter_id;

COMMIT;
