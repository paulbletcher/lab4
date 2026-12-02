
-- DE04 Phase 2
-- Baseline Query 2: Diagnosis and Procedure Combinations
--
-- Business question:
-- Which diagnoses and procedures commonly occur
-- together across the hospital network?
--
-- Measure:
-- Number of distinct encounters containing each
-- diagnosis-procedure combination.

BEGIN TRANSACTION READ ONLY;

SELECT
    d.icd10_code,
    p.cpt_code,

    COUNT(DISTINCT e.encounter_id)
        AS encounter_count

FROM clinical.encounters AS e

INNER JOIN clinical.diagnoses AS d
    ON e.encounter_id = d.encounter_id

INNER JOIN clinical.procedures AS p
    ON e.encounter_id = p.encounter_id

WHERE
    d.icd10_code IS NOT NULL
    AND p.cpt_code IS NOT NULL

GROUP BY
    d.icd10_code,
    p.cpt_code

ORDER BY
    encounter_count DESC,
    d.icd10_code,
    p.cpt_code;

COMMIT;
