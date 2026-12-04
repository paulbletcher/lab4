-- Validate diagnosis-procedure combination frequencies.

WITH baseline AS (
    SELECT
        d.icd10_code,
        p.cpt_code,
        COUNT(DISTINCT e.encounter_id) AS encounter_count
    FROM clinical.encounters AS e
    JOIN clinical.diagnoses AS d
        ON e.encounter_id = d.encounter_id
    JOIN clinical.procedures AS p
        ON e.encounter_id = p.encounter_id
    WHERE d.icd10_code IS NOT NULL
      AND p.cpt_code IS NOT NULL
    GROUP BY d.icd10_code, p.cpt_code
),

unique_diagnoses AS (
    SELECT DISTINCT encounter_id, icd10_code
    FROM clinical.diagnoses
    WHERE icd10_code IS NOT NULL
),

unique_procedures AS (
    SELECT DISTINCT encounter_id, cpt_code
    FROM clinical.procedures
    WHERE cpt_code IS NOT NULL
),

validation AS (
    SELECT
        d.icd10_code,
        p.cpt_code,
        COUNT(*) AS encounter_count
    FROM clinical.encounters AS e
    JOIN unique_diagnoses AS d
        ON e.encounter_id = d.encounter_id
    JOIN unique_procedures AS p
        ON e.encounter_id = p.encounter_id
    GROUP BY d.icd10_code, p.cpt_code
)

SELECT
    COUNT(b.encounter_count) AS baseline_combinations,
    COUNT(v.encounter_count) AS validated_combinations,
    SUM(b.encounter_count) AS baseline_total,
    SUM(v.encounter_count) AS validated_total,
    COUNT(*) FILTER (
        WHERE b.encounter_count
            IS DISTINCT FROM v.encounter_count
    ) AS mismatched_combinations
FROM baseline AS b
FULL OUTER JOIN validation AS v
    ON b.icd10_code = v.icd10_code
    AND b.cpt_code = v.cpt_code;