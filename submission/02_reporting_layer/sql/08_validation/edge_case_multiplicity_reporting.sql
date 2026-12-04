-- DE04 Phase 6.6 A: reporting bridge multiplicity.
-- Database: healthtech_reporting. First SELECT exports aggregates only.
-- Second SELECT is MEMORY-ONLY: stream identifiers without displaying/saving.
-- LEFT JOINs expose dangling members instead of hiding malformed associations.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;

WITH associations AS (
    SELECT 'diagnosis'::text AS kind, e.encounter_id, d.icd10_code AS code,
           e.encounter_key IS NULL OR d.diagnosis_key IS NULL
               OR COALESCE(btrim(d.icd10_code), '') = '' AS invalid_member
    FROM reporting.bridge_encounter_diagnosis b
    LEFT JOIN reporting.fact_encounter e USING (encounter_key)
    LEFT JOIN reporting.dim_diagnosis d USING (diagnosis_key)
    UNION ALL
    SELECT 'procedure', e.encounter_id, p.cpt_code,
           e.encounter_key IS NULL OR p.procedure_key IS NULL
               OR COALESCE(btrim(p.cpt_code), '') = ''
    FROM reporting.bridge_encounter_procedure b
    LEFT JOIN reporting.fact_encounter e USING (encounter_key)
    LEFT JOIN reporting.dim_procedure p USING (procedure_key)
), per_association AS (
    SELECT kind, encounter_id, code, COUNT(*) AS copies
    FROM associations GROUP BY kind, encounter_id, code
), per_encounter AS (
    SELECT kind, encounter_id, COUNT(DISTINCT code) AS distinct_codes
    FROM associations GROUP BY kind, encounter_id
)
SELECT a.kind, COUNT(*) AS bridge_record_count,
       COUNT(*) FILTER (WHERE a.invalid_member) AS invalid_member_count,
       (SELECT COUNT(*) FROM per_association p WHERE p.kind = a.kind)
           AS distinct_association_count,
       (SELECT COALESCE(SUM(p.copies - 1), 0) FROM per_association p WHERE p.kind = a.kind)
           AS duplicate_association_excess,
       (SELECT COUNT(*) FROM per_encounter p WHERE p.kind = a.kind AND p.distinct_codes > 1)
           AS multiple_distinct_code_encounter_count
FROM associations a GROUP BY a.kind ORDER BY a.kind;

SELECT kind, encounter_id, code
FROM (
    SELECT 'diagnosis'::text AS kind, e.encounter_id, d.icd10_code AS code
    FROM reporting.bridge_encounter_diagnosis b
    LEFT JOIN reporting.fact_encounter e USING (encounter_key)
    LEFT JOIN reporting.dim_diagnosis d USING (diagnosis_key)
    UNION ALL
    SELECT 'procedure', e.encounter_id, p.cpt_code
    FROM reporting.bridge_encounter_procedure b
    LEFT JOIN reporting.fact_encounter e USING (encounter_key)
    LEFT JOIN reporting.dim_procedure p USING (procedure_key)
) associations
ORDER BY kind COLLATE "C", encounter_id, code COLLATE "C";

COMMIT;
