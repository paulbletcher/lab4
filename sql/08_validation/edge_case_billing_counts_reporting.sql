-- DE04 Phase 6.6 B: billing multiplicity within associated reporting encounters.
-- Database: healthtech_reporting. MEMORY-ONLY rows, aggregate exports only.
-- No financial fields or diagnosis/procedure bridges are joined.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;

SELECT e.encounter_id, COUNT(*) AS billing_record_count,
       COUNT(DISTINCT b.billing_id) AS distinct_billing_record_count
FROM reporting.fact_encounter e
JOIN reporting.fact_billing b USING (encounter_key)
GROUP BY e.encounter_id ORDER BY e.encounter_id;

COMMIT;
