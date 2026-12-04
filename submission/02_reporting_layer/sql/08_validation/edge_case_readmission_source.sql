-- DE04 Phase 6.6 C: independent source flags and observed boundary cohorts.
-- Database: healthtech. First SELECT is MEMORY-ONLY per-index evidence.
-- Second SELECT exports only overlap counts. Never save/display index IDs.
-- Count date differences independently of Phase 5's EXISTS predicate.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;

WITH observation AS (
    SELECT MAX(admission_date) AS observation_end FROM clinical.encounters
), base AS (
    SELECT e.*, o.observation_end,
           COALESCE(p.patient_id IS NOT NULL AND e.admission_date IS NOT NULL
               AND e.discharge_date IS NOT NULL AND e.discharge_date >= e.admission_date,
               false) AS valid_index
    FROM clinical.encounters e
    LEFT JOIN clinical.patients p USING (patient_id)
    CROSS JOIN observation o
), returns AS (
    SELECT b.encounter_id,
           COUNT(*) FILTER (WHERE r.admission_date - b.discharge_date = 0) AS same_day_returns,
           COUNT(*) FILTER (WHERE r.admission_date - b.discharge_date = 1) AS day_1_returns,
           COUNT(*) FILTER (WHERE r.admission_date - b.discharge_date = 30) AS day_30_returns,
           COUNT(*) FILTER (WHERE r.admission_date - b.discharge_date = 31) AS day_31_returns,
           COUNT(*) FILTER (WHERE r.admission_date - b.discharge_date BETWEEN 1 AND 30)
               AS qualifying_returns
    FROM base b JOIN clinical.encounters r
      ON r.patient_id = b.patient_id AND r.encounter_id <> b.encounter_id
     AND r.admission_date BETWEEN b.discharge_date AND b.discharge_date + 31
    WHERE b.valid_index
    GROUP BY b.encounter_id
), assessed AS (
    SELECT b.encounter_id, b.observation_end, b.valid_index,
           COALESCE(b.valid_index AND b.discharge_date <= b.observation_end - 30, false)
               AS expected_eligible,
           COALESCE(b.valid_index AND b.discharge_date > b.observation_end - 30, false)
               AS incomplete_observation_window,
           COALESCE(r.same_day_returns, 0) AS same_day_returns,
           COALESCE(r.day_1_returns, 0) AS day_1_returns,
           COALESCE(r.day_30_returns, 0) AS day_30_returns,
           COALESCE(r.day_31_returns, 0) AS day_31_returns,
           COALESCE(r.qualifying_returns, 0) AS qualifying_returns
    FROM base b LEFT JOIN returns r USING (encounter_id)
)
SELECT *, CASE WHEN expected_eligible THEN qualifying_returns > 0 END AS expected_readmitted
FROM assessed ORDER BY encounter_id;

WITH observation AS (
    SELECT MAX(admission_date) AS observation_end FROM clinical.encounters
), eligible AS (
    SELECT e.encounter_id, e.patient_id, e.discharge_date
    FROM clinical.encounters e JOIN clinical.patients p USING (patient_id)
    CROSS JOIN observation o
    WHERE e.admission_date IS NOT NULL AND e.discharge_date IS NOT NULL
      AND e.discharge_date >= e.admission_date
      AND e.discharge_date <= o.observation_end - 30
), pairs AS (
    SELECT e.encounter_id AS index_id, r.encounter_id AS return_id
    FROM eligible e JOIN clinical.encounters r
      ON r.patient_id = e.patient_id AND r.encounter_id <> e.encounter_id
     AND r.admission_date - e.discharge_date BETWEEN 1 AND 30
), shared AS (
    SELECT return_id, COUNT(*) AS qualifying_index_count
    FROM pairs GROUP BY return_id HAVING COUNT(*) > 1
)
SELECT (SELECT COUNT(*) FROM shared) AS shared_return_encounter_count,
       (SELECT COALESCE(SUM(qualifying_index_count), 0) FROM shared) AS shared_return_index_pairs,
       (SELECT COUNT(DISTINCT p.index_id) FROM pairs p JOIN shared s USING (return_id))
           AS index_discharges_qualified_by_shared_returns,
       (SELECT COUNT(*) FROM (
           SELECT patient_id FROM eligible GROUP BY patient_id HAVING COUNT(*) > 1
       ) patients) AS patients_with_multiple_eligible_discharges;

COMMIT;
