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
