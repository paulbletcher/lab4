-- DE04: Relationship Validation
-- Task 1.5
-- Check 1: Patients -> Encounters
--
-- Purpose:
-- Determine whether encounter records reference
-- valid patient records.
--
-- Read-only validation. No source data is modified.

SELECT COUNT(*) AS total_encounters,
       COUNT(*) FILTER (
                        WHERE e.patient_id IS NULL) AS encounters_with_null_patient_id,
       COUNT(*) FILTER (
                        WHERE e.patient_id IS NOT NULL
                            AND p.patient_id IS NULL) AS encounters_with_orphaned_patient_id,
       COUNT(*) FILTER (
                        WHERE p.patient_id IS NOT NULL) AS encounters_with_valid_patient_reference
FROM clinical.encounters AS e
LEFT JOIN clinical.patients AS p ON e.patient_id = p.patient_id;

-- Check 2: Specialties -> Encounters
--
-- Purpose:
-- Determine whether encounters reference
-- valid specialty records.

SELECT COUNT(*) AS total_encounters,
       COUNT(*) FILTER (
                        WHERE e.specialty_id IS NULL) AS encounters_with_null_specialty_id,
       COUNT(*) FILTER (
                        WHERE e.specialty_id IS NOT NULL
                            AND s.specialty_id IS NULL) AS encounters_with_orphaned_specialty_id,
       COUNT(*) FILTER (
                        WHERE s.specialty_id IS NOT NULL) AS encounters_with_valid_specialty_reference
FROM clinical.encounters AS e
LEFT JOIN clinical.specialties AS s ON e.specialty_id = s.specialty_id;

-- Check 3: Encounters -> Diagnoses
--
-- Purpose:
-- Determine whether diagnosis records reference
-- valid encounter records.
--
-- This relationship supports diagnosis-procedure
-- combination reporting through a shared encounter.
-- LEFT JOIN keeps all diagnoses, including missing references.
-- A non-NULL diagnosis encounter ID with no parent match is orphaned.

SELECT COUNT(*) AS total_diagnoses,
       COUNT(*) FILTER (
                        WHERE d.encounter_id IS NULL) AS diagnoses_with_null_encounter_id,
       COUNT(*) FILTER (
                        WHERE d.encounter_id IS NOT NULL
                            AND e.encounter_id IS NULL) AS diagnoses_with_orphaned_encounter_id,
       COUNT(*) FILTER (
                        WHERE e.encounter_id IS NOT NULL) AS diagnoses_with_valid_encounter_reference
FROM clinical.diagnoses AS d
LEFT JOIN clinical.encounters AS e ON d.encounter_id = e.encounter_id;

-- Check 4: Encounters -> Procedures
--
-- Purpose:
-- Determine whether procedure records reference
-- valid encounter records.
--
-- This relationship supports diagnosis-procedure
-- combination reporting through a shared encounter.
-- LEFT JOIN keeps all procedures, including missing references.
-- A non-NULL procedure encounter ID with no parent match is orphaned.

SELECT COUNT(*) AS total_procedures,
       COUNT(*) FILTER (
                        WHERE pr.encounter_id IS NULL) AS procedures_with_null_encounter_id,
       COUNT(*) FILTER (
                        WHERE pr.encounter_id IS NOT NULL
                            AND e.encounter_id IS NULL) AS procedures_with_orphaned_encounter_id,
       COUNT(*) FILTER (
                        WHERE e.encounter_id IS NOT NULL) AS procedures_with_valid_encounter_reference
FROM clinical.procedures AS pr
LEFT JOIN clinical.encounters AS e ON pr.encounter_id = e.encounter_id;

-- Check 5: Encounters -> Billing
--
-- Purpose:
-- Determine whether billing records reference
-- valid encounter records.
--
-- This relationship links billing to encounter specialties
-- for monthly revenue reporting.
-- LEFT JOIN keeps all billing records, including missing references.
-- A non-NULL billing encounter ID with no parent match is orphaned.

SELECT COUNT(*) AS total_billing_records,
       COUNT(*) FILTER (
                        WHERE b.encounter_id IS NULL) AS billing_records_with_null_encounter_id,
       COUNT(*) FILTER (
                        WHERE b.encounter_id IS NOT NULL
                            AND e.encounter_id IS NULL) AS billing_records_with_orphaned_encounter_id,
       COUNT(*) FILTER (
                        WHERE e.encounter_id IS NOT NULL) AS billing_records_with_valid_encounter_reference
FROM clinical.billing AS b
LEFT JOIN clinical.encounters AS e ON b.encounter_id = e.encounter_id;
