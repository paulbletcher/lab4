
-- DE04: Normalization Assessment
-- Task 1.7
--
-- Check 1: Hospital name consistency
--
-- Purpose:
-- Determine whether the same hospital ID is
-- associated with multiple distinct hospital names.
--
-- Repeated hospital information can introduce
-- update anomalies and inconsistent reporting.

WITH hospital_name_counts AS (
    SELECT
        hospital_id,
        COUNT(*) AS department_count,
        COUNT(DISTINCT hospital_name) AS distinct_hospital_names
    FROM clinical.departments
    WHERE hospital_id IS NOT NULL
    GROUP BY hospital_id
)

SELECT
    COUNT(*) AS total_hospitals,

    COUNT(*) FILTER (
        WHERE distinct_hospital_names = 1
    ) AS hospitals_with_consistent_names,

    COUNT(*) FILTER (
        WHERE distinct_hospital_names > 1
    ) AS hospitals_with_inconsistent_names,

    COUNT(*) FILTER (
        WHERE distinct_hospital_names = 0
    ) AS hospitals_without_names

FROM hospital_name_counts;


-- Check 2: Hospital information completeness and redundancy
--
-- Purpose:
-- Measure missing and repeated hospital information
-- stored across department records.
--
-- Repeating hospital details can expose departments to
-- insertion, update and deletion anomalies.
-- Complete information requires a hospital ID and a nonblank name.
-- Whitespace-only names are missing, including spaces and tabs.
-- Nonblank names are compared exactly using the C collation.
-- No trimming, case conversion or source changes are performed.

WITH hospital_information AS (
    SELECT
        d.hospital_id,
        d.hospital_name COLLATE "C" AS hospital_name,
        (
            d.hospital_id IS NOT NULL
            AND d.hospital_name IS NOT NULL
            AND d.hospital_name !~ '^[[:space:]]*$'
        ) AS has_complete_hospital_information
    FROM clinical.departments AS d
)

SELECT
    COUNT(*) AS total_departments,

    COUNT(*) FILTER (
        WHERE hospital_id IS NULL
    ) AS departments_with_null_hospital_id,

    COUNT(*) FILTER (
        WHERE hospital_name IS NULL
    ) AS departments_with_null_hospital_name,

    COUNT(*) FILTER (
        WHERE hospital_name IS NOT NULL
            AND hospital_name ~ '^[[:space:]]*$'
    ) AS departments_with_blank_hospital_name,

    COUNT(*) FILTER (
        WHERE has_complete_hospital_information
    ) AS departments_with_complete_hospital_information,

    COUNT(DISTINCT (hospital_id, hospital_name)) FILTER (
        WHERE has_complete_hospital_information
    ) AS distinct_complete_hospital_id_name_combinations,

    -- Count repetitions beyond the first occurrence of each pair.
    -- Repeated hospital information does not mean duplicate departments.
    COUNT(*) FILTER (
        WHERE has_complete_hospital_information
    ) - COUNT(DISTINCT (hospital_id, hospital_name)) FILTER (
        WHERE has_complete_hospital_information
    ) AS redundant_hospital_information_occurrences

FROM hospital_information;

-- Check 3: ICD-10 code and description consistency
--
-- Purpose:
-- Determine whether the same ICD-10 code is
-- associated with multiple distinct descriptions.
--
-- Storing descriptions repeatedly can introduce
-- inconsistent terminology across diagnosis records.
-- NULL, empty and whitespace-only strings are treated as missing.
-- Nonblank codes and descriptions retain their exact text.
-- C collation preserves differences in case and surrounding whitespace.
-- No source values are standardized or modified.

WITH diagnosis_values AS (
    SELECT
        d.icd10_code COLLATE "C" AS icd10_code,
        d.icd10_description COLLATE "C" AS icd10_description,
        (
            d.icd10_code IS NULL
            OR d.icd10_code ~ '^[[:space:]]*$'
        ) AS missing_code,
        (
            d.icd10_description IS NULL
            OR d.icd10_description ~ '^[[:space:]]*$'
        ) AS missing_description
    FROM clinical.diagnoses AS d
),
code_description_counts AS (
    -- Keep one summary per nonblank code.
    -- Missing descriptions do not count as distinct descriptions.
    SELECT
        icd10_code,
        COUNT(*) AS diagnosis_count,
        COUNT(DISTINCT icd10_description) FILTER (
            WHERE NOT missing_description
        ) AS distinct_descriptions
    FROM diagnosis_values
    WHERE NOT missing_code
    GROUP BY icd10_code
),
diagnosis_summary AS (
    SELECT
        COUNT(*) AS total_diagnosis_records,
        COUNT(*) FILTER (
            WHERE missing_code
        ) AS records_with_null_or_blank_icd10_code,
        COUNT(*) FILTER (
            WHERE missing_description
        ) AS records_with_null_or_blank_description
    FROM diagnosis_values
),
code_summary AS (
    SELECT
        COUNT(*) AS distinct_nonblank_icd10_codes,
        COUNT(*) FILTER (
            WHERE distinct_descriptions = 1
        ) AS codes_with_one_nonblank_description,
        COUNT(*) FILTER (
            WHERE distinct_descriptions > 1
        ) AS codes_with_multiple_nonblank_descriptions,
        COUNT(*) FILTER (
            WHERE distinct_descriptions = 0
        ) AS codes_without_nonblank_description,
        -- Include every record carrying a code with multiple descriptions,
        -- even if a particular record has a missing description.
        COALESCE(SUM(diagnosis_count) FILTER (
            WHERE distinct_descriptions > 1
        ), 0) AS diagnosis_records_for_codes_with_multiple_descriptions
    FROM code_description_counts
)

-- Both summaries contain one row, so this join cannot multiply records.
SELECT
    ds.total_diagnosis_records,
    ds.records_with_null_or_blank_icd10_code,
    ds.records_with_null_or_blank_description,
    cs.distinct_nonblank_icd10_codes,
    cs.codes_with_one_nonblank_description,
    cs.codes_with_multiple_nonblank_descriptions,
    cs.codes_without_nonblank_description,
    cs.diagnosis_records_for_codes_with_multiple_descriptions
FROM diagnosis_summary AS ds
CROSS JOIN code_summary AS cs;

-- Check 4: CPT code and description consistency
--
-- Purpose:
-- Determine whether the same CPT code is
-- associated with multiple distinct descriptions.
--
-- Repeated descriptions can introduce inconsistent
-- terminology across procedure records.
-- NULL, empty and whitespace-only strings are treated as missing.
-- Nonblank codes and descriptions are compared exactly with C collation,
-- retaining case and surrounding whitespace without source changes.

WITH procedure_values AS (
    SELECT
        pr.cpt_code COLLATE "C" AS cpt_code,
        pr.cpt_description COLLATE "C" AS cpt_description,
        (
            pr.cpt_code IS NULL
            OR pr.cpt_code ~ '^[[:space:]]*$'
        ) AS missing_code,
        (
            pr.cpt_description IS NULL
            OR pr.cpt_description ~ '^[[:space:]]*$'
        ) AS missing_description
    FROM clinical.procedures AS pr
),
code_description_counts AS (
    -- Count distinct nonblank descriptions for each nonblank code.
    SELECT
        cpt_code,
        COUNT(*) AS procedure_count,
        COUNT(DISTINCT cpt_description) FILTER (
            WHERE NOT missing_description
        ) AS distinct_descriptions
    FROM procedure_values
    WHERE NOT missing_code
    GROUP BY cpt_code
),
procedure_summary AS (
    SELECT
        COUNT(*) AS total_procedure_records,
        COUNT(*) FILTER (
            WHERE missing_code
        ) AS records_with_null_or_blank_cpt_code,
        COUNT(*) FILTER (
            WHERE missing_description
        ) AS records_with_null_or_blank_description
    FROM procedure_values
),
code_summary AS (
    SELECT
        COUNT(*) AS distinct_nonblank_cpt_codes,
        COUNT(*) FILTER (
            WHERE distinct_descriptions = 1
        ) AS codes_with_one_nonblank_description,
        COUNT(*) FILTER (
            WHERE distinct_descriptions > 1
        ) AS codes_with_multiple_nonblank_descriptions,
        COUNT(*) FILTER (
            WHERE distinct_descriptions = 0
        ) AS codes_without_nonblank_description,
        -- Count all records for the affected codes, including any
        -- records whose own description is missing.
        COALESCE(SUM(procedure_count) FILTER (
            WHERE distinct_descriptions > 1
        ), 0) AS procedure_records_for_codes_with_multiple_descriptions
    FROM code_description_counts
)

SELECT
    ps.total_procedure_records,
    ps.records_with_null_or_blank_cpt_code,
    ps.records_with_null_or_blank_description,
    cs.distinct_nonblank_cpt_codes,
    cs.codes_with_one_nonblank_description,
    cs.codes_with_multiple_nonblank_descriptions,
    cs.codes_without_nonblank_description,
    cs.procedure_records_for_codes_with_multiple_descriptions
FROM procedure_summary AS ps
CROSS JOIN code_summary AS cs;

-- Check 5: Encounter and provider specialty consistency
--
-- Purpose:
-- Compare encounter specialties with the specialties
-- currently recorded for their matching providers.
--
-- Specialty attribution supports activity, readmission
-- and revenue reporting.
-- LEFT JOIN keeps encounters with NULL or orphaned provider references.
-- As in hypothesis H04, only matched providers with both specialty
-- identifiers recorded are comparable.
-- The four main categories are NULL provider, orphaned provider,
-- matched provider with missing specialty, and comparable encounter.
-- Matching and different specialties divide the comparable category.
-- A difference may reflect historical or encounter-specific information,
-- so it does not by itself establish an error or a 3NF violation.

WITH specialty_comparison_counts AS (
    SELECT
        COUNT(*) AS total_encounters,

        COUNT(*) FILTER (
            WHERE e.provider_id IS NULL
        ) AS encounters_with_null_provider_id,

        COUNT(*) FILTER (
            WHERE e.provider_id IS NOT NULL
                AND p.provider_id IS NULL
        ) AS encounters_with_orphaned_provider_id,

        COUNT(*) FILTER (
            WHERE p.provider_id IS NOT NULL
                AND (e.specialty_id IS NULL OR p.specialty_id IS NULL)
        ) AS matched_provider_encounters_with_missing_specialty,

        COUNT(*) FILTER (
            WHERE p.provider_id IS NOT NULL
                AND e.specialty_id IS NOT NULL
                AND p.specialty_id IS NOT NULL
        ) AS comparable_encounters,

        COUNT(*) FILTER (
            WHERE p.provider_id IS NOT NULL
                AND e.specialty_id = p.specialty_id
        ) AS encounters_with_matching_specialty_ids,

        COUNT(*) FILTER (
            WHERE p.provider_id IS NOT NULL
                AND e.specialty_id <> p.specialty_id
        ) AS encounters_with_different_specialty_ids

    FROM clinical.encounters AS e
    LEFT JOIN clinical.providers AS p
        ON e.provider_id = p.provider_id
)

SELECT
    total_encounters,
    encounters_with_null_provider_id,
    encounters_with_orphaned_provider_id,
    matched_provider_encounters_with_missing_specialty,
    comparable_encounters,
    encounters_with_matching_specialty_ids,
    encounters_with_different_specialty_ids,
    -- Use comparable encounters as the denominator.
    -- NULLIF returns a NULL percentage if none are comparable.
    ROUND(
        100.0 * encounters_with_different_specialty_ids
        / NULLIF(comparable_encounters, 0),
        2
    ) AS comparable_encounters_with_different_specialties_pct
FROM specialty_comparison_counts;

-- Check 6: Potential multi-valued diagnosis and procedure codes
--
-- Purpose:
-- Flag code cells containing possible lists of codes
-- as an initial check of business-value atomicity for 1NF.
--
-- Search code columns only for commas, semicolons and vertical bars.
-- Decimal points in ICD-10 codes are not treated as delimiters.
-- NULL, blank and whitespace-only codes do not match this pattern
-- and remain included in the total record counts.
-- Each record is counted once even if it contains several delimiters.
-- Descriptions are not searched, and no code values are modified.
-- Delimiters flag potential issues, not confirmed lists or 1NF violations.

WITH diagnosis_delimiter_counts AS (
    SELECT
        COUNT(*) AS total_diagnosis_records,
        COUNT(*) FILTER (
            WHERE d.icd10_code ~ '[,;|]'
        ) AS diagnosis_records_with_potential_multi_value_delimiters
    FROM clinical.diagnoses AS d
),
procedure_delimiter_counts AS (
    SELECT
        COUNT(*) AS total_procedure_records,
        COUNT(*) FILTER (
            WHERE pr.cpt_code ~ '[,;|]'
        ) AS procedure_records_with_potential_multi_value_delimiters
    FROM clinical.procedures AS pr
)

SELECT
    dc.total_diagnosis_records,
    dc.diagnosis_records_with_potential_multi_value_delimiters,
    pc.total_procedure_records,
    pc.procedure_records_with_potential_multi_value_delimiters
FROM diagnosis_delimiter_counts AS dc
CROSS JOIN procedure_delimiter_counts AS pc;

