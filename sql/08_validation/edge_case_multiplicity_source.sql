-- DE04 Phase 6.6 A: source multiplicity and expected bridge associations.
-- Database: healthtech. First SELECT exports aggregates only.
-- Second SELECT is MEMORY-ONLY: stream identifiers without displaying/saving.
-- Repeated usable codes collapse once per encounter; original codes remain.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;

WITH records AS (
    SELECT 'diagnosis'::text AS kind, e.encounter_id, d.icd10_code AS code
    FROM clinical.diagnoses d JOIN clinical.encounters e USING (encounter_id)
    UNION ALL
    SELECT 'procedure', e.encounter_id, p.cpt_code
    FROM clinical.procedures p JOIN clinical.encounters e USING (encounter_id)
), per_encounter AS (
    SELECT kind, encounter_id, COUNT(*) AS raw_records,
           COUNT(*) FILTER (WHERE btrim(code) <> '') AS usable_records,
           COUNT(DISTINCT code) FILTER (WHERE btrim(code) <> '') AS distinct_codes
    FROM records GROUP BY kind, encounter_id
)
SELECT kind,
       SUM(raw_records) AS valid_encounter_record_count,
       COUNT(*) FILTER (WHERE raw_records > 1) AS multiple_record_encounter_count,
       SUM(usable_records) AS usable_record_count,
       SUM(distinct_codes) AS distinct_association_count,
       COUNT(*) FILTER (WHERE distinct_codes > 1) AS multiple_distinct_code_encounter_count,
       SUM(usable_records - distinct_codes) AS duplicate_record_excess,
       SUM(raw_records - usable_records) AS excluded_missing_code_records
FROM per_encounter GROUP BY kind ORDER BY kind;

SELECT kind, encounter_id, code
FROM (
    SELECT DISTINCT 'diagnosis'::text AS kind, e.encounter_id, d.icd10_code AS code
    FROM clinical.encounters e JOIN clinical.diagnoses d USING (encounter_id)
    WHERE btrim(d.icd10_code) <> ''
    UNION ALL
    SELECT DISTINCT 'procedure', e.encounter_id, p.cpt_code
    FROM clinical.encounters e JOIN clinical.procedures p USING (encounter_id)
    WHERE btrim(p.cpt_code) <> ''
) associations
ORDER BY kind COLLATE "C", encounter_id, code COLLATE "C";

COMMIT;
