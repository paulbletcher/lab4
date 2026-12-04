-- Phase 5; called by refresh_reporting.py in ONE reporting transaction.
-- No BEGIN/COMMIT here. The caller owns the ADR-006 advisory lock throughout.
-- All temporary objects can be reused to validate an unchanged staged snapshot.
-- Keys are allocated under that lock from retained maxima, without altering
-- Phase 4 DDL or introducing nontransactional sequence allocation.

DO $guard$
BEGIN
    IF current_database() NOT IN ('healthtech_reporting', 'healthtech_reporting_4', 'healthtech_reporting_12') THEN
        RAISE EXCEPTION 'Unexpected reporting database';
    END IF;
    IF EXISTS (SELECT 1 FROM reporting.dim_date WHERE date_key = 0 AND full_date IS NOT NULL)
       OR EXISTS (SELECT 1 FROM reporting.dim_specialty WHERE specialty_key = 0 AND specialty_id IS NOT NULL)
       OR EXISTS (SELECT 1 FROM reporting.dim_visit_type WHERE visit_type_key = 0 AND visit_type IS NOT NULL)
       OR EXISTS (SELECT 1 FROM reporting.dim_date WHERE date_key <> 0 AND full_date IS NULL)
       OR EXISTS (SELECT 1 FROM reporting.dim_specialty WHERE specialty_key <> 0 AND specialty_id IS NULL)
       OR EXISTS (SELECT 1 FROM reporting.dim_visit_type WHERE visit_type_key <> 0 AND visit_type IS NULL) THEN
        RAISE EXCEPTION 'Invalid unknown dimension member';
    END IF;
END;
$guard$;

INSERT INTO reporting.dim_date (date_key) VALUES (0) ON CONFLICT (date_key) DO NOTHING;
INSERT INTO reporting.dim_specialty VALUES (0, NULL, 'Unknown')
ON CONFLICT (specialty_key) DO NOTHING;
-- Key 0 is designated here for the visit-type unknown member (DDL reserves none).
-- A literal recorded category 'Unknown' remains a distinct natural-key member.
INSERT INTO reporting.dim_visit_type VALUES (0, NULL, 'Unknown')
ON CONFLICT (visit_type_key) DO NOTHING;

WITH dates AS (
    SELECT admission_date AS d FROM pg_temp.stg_encounters
    UNION SELECT discharge_date FROM pg_temp.stg_encounters
    UNION SELECT billed_at FROM pg_temp.stg_billing
), all_dates AS (
    SELECT d FROM dates WHERE d IS NOT NULL
    UNION SELECT date_trunc('month', d)::date FROM dates WHERE d IS NOT NULL
)
INSERT INTO reporting.dim_date
SELECT to_char(d, 'YYYYMMDD')::integer, d, extract(day FROM d),
       to_char(d, 'FMDay'), extract(month FROM d), to_char(d, 'FMMonth'),
       extract(quarter FROM d), extract(year FROM d)
FROM all_dates ON CONFLICT (date_key) DO NOTHING;

INSERT INTO reporting.dim_specialty
SELECT (SELECT greatest(coalesce(max(specialty_key), 0), 0) FROM reporting.dim_specialty)
           + row_number() OVER (ORDER BY s.specialty_id), s.specialty_id, s.specialty_name
FROM pg_temp.stg_specialties s
WHERE NOT EXISTS (SELECT 1 FROM reporting.dim_specialty d WHERE d.specialty_id = s.specialty_id);
UPDATE reporting.dim_specialty d SET specialty_name = s.specialty_name
FROM pg_temp.stg_specialties s WHERE d.specialty_id = s.specialty_id;

INSERT INTO reporting.dim_patient
SELECT (SELECT greatest(coalesce(max(patient_key), 0), 0) FROM reporting.dim_patient)
           + row_number() OVER (ORDER BY s.patient_id), s.patient_id
FROM pg_temp.stg_patients s
WHERE NOT EXISTS (SELECT 1 FROM reporting.dim_patient d WHERE d.patient_id = s.patient_id);

WITH categories AS (
    SELECT DISTINCT visit_type FROM pg_temp.stg_encounters WHERE btrim(visit_type) <> ''
)
INSERT INTO reporting.dim_visit_type
SELECT (SELECT greatest(coalesce(max(visit_type_key), 0), 0) FROM reporting.dim_visit_type)
           + row_number() OVER (ORDER BY s.visit_type), s.visit_type,
       CASE s.visit_type WHEN 'outpatient' THEN 'Outpatient'
                        WHEN 'inpatient' THEN 'Inpatient'
                        WHEN 'emergency' THEN 'Emergency' ELSE s.visit_type END
FROM categories s WHERE NOT EXISTS (
    SELECT 1 FROM reporting.dim_visit_type d WHERE d.visit_type = s.visit_type
);

-- btrim is ONLY a usability test. Stored codes and categories are never trimmed,
-- uppercased or stripped of punctuation. Conflicting usable labels become NULL.
CREATE OR REPLACE TEMP VIEW diagnosis_labels AS
SELECT icd10_code AS code,
       CASE WHEN count(DISTINCT icd10_description) FILTER (WHERE btrim(icd10_description) <> '') = 1
            THEN min(icd10_description) FILTER (WHERE btrim(icd10_description) <> '') END AS description,
       count(DISTINCT icd10_description) FILTER (WHERE btrim(icd10_description) <> '') > 1 AS conflict
FROM pg_temp.stg_diagnoses WHERE btrim(icd10_code) <> '' GROUP BY icd10_code;
CREATE OR REPLACE TEMP VIEW procedure_labels AS
SELECT cpt_code AS code,
       CASE WHEN count(DISTINCT cpt_description) FILTER (WHERE btrim(cpt_description) <> '') = 1
            THEN min(cpt_description) FILTER (WHERE btrim(cpt_description) <> '') END AS description,
       count(DISTINCT cpt_description) FILTER (WHERE btrim(cpt_description) <> '') > 1 AS conflict
FROM pg_temp.stg_procedures WHERE btrim(cpt_code) <> '' GROUP BY cpt_code;

INSERT INTO reporting.dim_diagnosis
SELECT (SELECT greatest(coalesce(max(diagnosis_key), 0), 0) FROM reporting.dim_diagnosis)
           + row_number() OVER (ORDER BY s.code), s.code, s.description
FROM pg_temp.diagnosis_labels s
WHERE NOT EXISTS (SELECT 1 FROM reporting.dim_diagnosis d WHERE d.icd10_code = s.code);
UPDATE reporting.dim_diagnosis d SET icd10_description = s.description
FROM pg_temp.diagnosis_labels s WHERE d.icd10_code = s.code;
INSERT INTO reporting.dim_procedure
SELECT (SELECT greatest(coalesce(max(procedure_key), 0), 0) FROM reporting.dim_procedure)
           + row_number() OVER (ORDER BY s.code), s.code, s.description
FROM pg_temp.procedure_labels s
WHERE NOT EXISTS (SELECT 1 FROM reporting.dim_procedure d WHERE d.cpt_code = s.code);
UPDATE reporting.dim_procedure d SET cpt_description = s.description
FROM pg_temp.procedure_labels s WHERE d.cpt_code = s.code;

-- Track only changes to the raw department identifier, including NULL changes.
-- Missing/unmatched departments retain their source identifiers, with unresolved
-- denormalized attributes. A later description correction is a Type 1 update.
UPDATE reporting.dim_provider d SET valid_to = c.snapshot_at, is_current = false
FROM pg_temp.stg_providers s CROSS JOIN pg_temp.refresh_context c
WHERE d.provider_id = s.provider_id AND d.is_current
  AND d.department_id IS DISTINCT FROM s.department_id;

INSERT INTO reporting.dim_provider
SELECT (SELECT greatest(coalesce(max(provider_key), 0), 0) FROM reporting.dim_provider)
           + row_number() OVER (ORDER BY s.provider_id),
       s.provider_id, s.full_name, s.npi, s.active, s.hired_at,
       s.department_id, dep.department_name, dep.hospital_id, dep.hospital_name,
       c.snapshot_at, NULL, true
FROM pg_temp.stg_providers s
LEFT JOIN pg_temp.stg_departments dep USING (department_id)
CROSS JOIN pg_temp.refresh_context c
WHERE NOT EXISTS (
    SELECT 1 FROM reporting.dim_provider d WHERE d.provider_id = s.provider_id AND d.is_current
);

UPDATE reporting.dim_provider d
SET full_name = s.full_name, npi = s.npi, active = s.active, hired_at = s.hired_at,
    department_name = dep.department_name, hospital_id = dep.hospital_id,
    hospital_name = dep.hospital_name
FROM pg_temp.stg_providers s LEFT JOIN pg_temp.stg_departments dep USING (department_id)
WHERE d.provider_id = s.provider_id AND d.is_current;
-- Providers absent from this snapshot retain their history, including their last
-- observed current version; absence alone does not establish a transfer date.

CREATE INDEX IF NOT EXISTS stg_encounters_patient_admission_idx
ON pg_temp.stg_encounters (patient_id, admission_date);

-- Full-day UTC coverage is required because encounters have no event times.
-- A version beginning/ending during that day cannot identify an unambiguous
-- assignment. Never extrapolate beyond the snapshot, backdate the first version,
-- or contradict a recorded encounter department. A missing source provider or
-- NULL observed department also remains unresolved. Unmatched non-NULL
-- department identifiers remain recorded evidence, with NULL descriptions.
CREATE OR REPLACE TEMP VIEW encounter_provider_mapping AS
SELECT e.encounter_id, p.provider_key
FROM pg_temp.stg_encounters e
LEFT JOIN pg_temp.stg_providers s ON s.provider_id = e.provider_id
LEFT JOIN reporting.dim_provider p
  ON p.provider_id = s.provider_id
 AND p.department_id IS NOT NULL
 AND p.valid_from <= e.admission_date::timestamp AT TIME ZONE 'UTC'
 AND (p.valid_to IS NULL OR p.valid_to >= (e.admission_date + 1)::timestamp AT TIME ZONE 'UTC')
 AND (e.admission_date + 1)::timestamp AT TIME ZONE 'UTC' <= (SELECT snapshot_at FROM pg_temp.refresh_context)
 AND (e.department_id IS NULL OR e.department_id = p.department_id);

-- Dependency-safe DELETE/INSERT rebuilds. Ordinary readers retain committed data.
DELETE FROM reporting.agg_monthly_specialty_activity;
DELETE FROM reporting.agg_diagnosis_procedure;
DELETE FROM reporting.agg_specialty_readmission;
DELETE FROM reporting.agg_monthly_specialty_revenue;
DELETE FROM reporting.bridge_encounter_diagnosis;
DELETE FROM reporting.bridge_encounter_procedure;
DELETE FROM reporting.fact_billing;
DELETE FROM reporting.fact_encounter;

WITH new_keys AS (
    SELECT s.encounter_id,
           (SELECT greatest(coalesce(max(encounter_key), 0), 0) FROM pg_temp.old_encounter_keys)
               + row_number() OVER (ORDER BY s.encounter_id) AS encounter_key
    FROM pg_temp.stg_encounters s
    WHERE NOT EXISTS (SELECT 1 FROM pg_temp.old_encounter_keys o WHERE o.encounter_id = s.encounter_id)
), eligibility AS (
    SELECT e.*,
           coalesce(p.patient_id IS NOT NULL AND e.admission_date IS NOT NULL
               AND e.discharge_date >= e.admission_date
               AND e.discharge_date <= (SELECT max(admission_date) FROM pg_temp.stg_encounters) - 30,
               false) AS eligible
    FROM pg_temp.stg_encounters e LEFT JOIN pg_temp.stg_patients p USING (patient_id)
)
INSERT INTO reporting.fact_encounter
SELECT coalesce(o.encounter_key, n.encounter_key), e.encounter_id,
       e.patient_id, e.provider_id, e.specialty_id, e.department_id,
       p.patient_key, m.provider_key, coalesce(s.specialty_key, 0), coalesce(v.visit_type_key, 0),
       coalesce(to_char(e.admission_date, 'YYYYMMDD')::integer, 0),
       coalesce(to_char(e.discharge_date, 'YYYYMMDD')::integer, 0),
       e.admission_source, e.discharge_disposition, e.eligible,
       CASE WHEN e.eligible THEN EXISTS (
           SELECT 1 FROM pg_temp.stg_encounters r
           WHERE r.patient_id = e.patient_id AND r.encounter_id <> e.encounter_id
             AND r.admission_date > e.discharge_date
             AND r.admission_date <= e.discharge_date + 30
       ) END
FROM eligibility e
LEFT JOIN pg_temp.old_encounter_keys o USING (encounter_id)
LEFT JOIN new_keys n USING (encounter_id)
LEFT JOIN pg_temp.stg_patients sp ON sp.patient_id = e.patient_id
LEFT JOIN reporting.dim_patient p ON p.patient_id = sp.patient_id
LEFT JOIN pg_temp.stg_specialties ss ON ss.specialty_id = e.specialty_id
LEFT JOIN reporting.dim_specialty s ON s.specialty_id = ss.specialty_id
LEFT JOIN reporting.dim_visit_type v ON v.visit_type = e.visit_type AND btrim(e.visit_type) <> ''
LEFT JOIN pg_temp.encounter_provider_mapping m USING (encounter_id);

WITH new_keys AS (
    SELECT s.billing_id,
           (SELECT greatest(coalesce(max(billing_key), 0), 0) FROM pg_temp.old_billing_keys)
               + row_number() OVER (ORDER BY s.billing_id) AS billing_key
    FROM pg_temp.stg_billing s
    WHERE NOT EXISTS (SELECT 1 FROM pg_temp.old_billing_keys o WHERE o.billing_id = s.billing_id)
)
INSERT INTO reporting.fact_billing
SELECT coalesce(o.billing_key, n.billing_key), b.billing_id, b.encounter_id,
       e.encounter_key, coalesce(e.specialty_key, 0),
       coalesce(to_char(b.billed_at, 'YYYYMMDD')::integer, 0),
       b.charge_amount, b.paid_amount, b.payer_type, b.payment_status
FROM pg_temp.stg_billing b
LEFT JOIN pg_temp.old_billing_keys o USING (billing_id)
LEFT JOIN new_keys n USING (billing_id)
LEFT JOIN reporting.fact_encounter e USING (encounter_id);

INSERT INTO reporting.bridge_encounter_diagnosis
SELECT DISTINCT e.encounter_key, d.diagnosis_key
FROM pg_temp.stg_diagnoses s JOIN reporting.fact_encounter e USING (encounter_id)
JOIN reporting.dim_diagnosis d USING (icd10_code) WHERE btrim(s.icd10_code) <> '';
INSERT INTO reporting.bridge_encounter_procedure
SELECT DISTINCT e.encounter_key, d.procedure_key
FROM pg_temp.stg_procedures s JOIN reporting.fact_encounter e USING (encounter_id)
JOIN reporting.dim_procedure d USING (cpt_code) WHERE btrim(s.cpt_code) <> '';

INSERT INTO reporting.agg_monthly_specialty_activity
SELECT coalesce(to_char(date_trunc('month', d.full_date), 'YYYYMMDD')::integer, 0),
       e.specialty_key, e.visit_type_key, count(*), count(DISTINCT e.patient_key)
FROM reporting.fact_encounter e JOIN reporting.dim_date d ON d.date_key = e.admission_date_key
GROUP BY 1, 2, 3;
INSERT INTO reporting.agg_diagnosis_procedure
SELECT d.diagnosis_key, p.procedure_key, count(*)
FROM reporting.bridge_encounter_diagnosis d
JOIN reporting.bridge_encounter_procedure p USING (encounter_key) GROUP BY 1, 2;
INSERT INTO reporting.agg_specialty_readmission
SELECT specialty_key, count(*) FILTER (WHERE readmission_eligible),
       count(*) FILTER (WHERE readmitted_within_30_days)
FROM reporting.fact_encounter GROUP BY specialty_key;
INSERT INTO reporting.agg_monthly_specialty_revenue
SELECT coalesce(to_char(date_trunc('month', d.full_date), 'YYYYMMDD')::integer, 0),
       b.specialty_key, count(*), sum(b.charge_amount), sum(b.paid_amount)
FROM reporting.fact_billing b JOIN reporting.dim_date d ON d.date_key = b.billing_date_key
GROUP BY 1, 2;

-- Independent reconciliation projections derive business results from staging,
-- rather than aggregating the loaded fact flags or comparing summary grand totals.
CREATE OR REPLACE TEMP VIEW expected_readmission_outcomes AS
WITH candidates AS (
    SELECT e.encounter_id, e.patient_id, e.discharge_date,
           CASE WHEN p.patient_id IS NULL OR e.admission_date IS NULL OR e.discharge_date IS NULL
                     OR e.discharge_date < e.admission_date
                     OR e.discharge_date + 30 > (SELECT max(admission_date) FROM pg_temp.stg_encounters)
                THEN false ELSE true END AS eligible
    FROM pg_temp.stg_encounters e LEFT JOIN pg_temp.stg_patients p USING (patient_id)
)
SELECT c.encounter_id, c.eligible,
       CASE WHEN c.eligible THEN (
           SELECT min(r.admission_date) <= c.discharge_date + 30
           FROM pg_temp.stg_encounters r
           WHERE r.patient_id = c.patient_id AND r.encounter_id <> c.encounter_id
             AND r.admission_date > c.discharge_date
       ) IS TRUE END AS readmitted
FROM candidates c;

CREATE OR REPLACE TEMP VIEW expected_activity AS
SELECT coalesce(to_char(date_trunc('month', e.admission_date), 'YYYYMMDD')::integer, 0) AS month_key,
       coalesce(s.specialty_key, 0) AS specialty_key, coalesce(v.visit_type_key, 0) AS visit_type_key,
       count(*) AS encounter_count, count(DISTINCT p.patient_id) AS distinct_patient_count
FROM pg_temp.stg_encounters e
LEFT JOIN pg_temp.stg_patients p USING (patient_id)
LEFT JOIN pg_temp.stg_specialties ss USING (specialty_id)
LEFT JOIN reporting.dim_specialty s ON s.specialty_id = ss.specialty_id
LEFT JOIN reporting.dim_visit_type v ON v.visit_type = e.visit_type AND btrim(e.visit_type) <> ''
GROUP BY 1, 2, 3;
CREATE OR REPLACE TEMP VIEW expected_combinations AS
SELECT d.diagnosis_key, p.procedure_key, count(DISTINCT e.encounter_id) AS encounter_count
FROM pg_temp.stg_encounters e
JOIN pg_temp.stg_diagnoses sd USING (encounter_id)
JOIN pg_temp.stg_procedures sp USING (encounter_id)
JOIN reporting.dim_diagnosis d ON d.icd10_code = sd.icd10_code
JOIN reporting.dim_procedure p ON p.cpt_code = sp.cpt_code
WHERE btrim(sd.icd10_code) <> '' AND btrim(sp.cpt_code) <> '' GROUP BY 1, 2;
CREATE OR REPLACE TEMP VIEW expected_readmission AS
SELECT coalesce(s.specialty_key, 0) AS specialty_key,
       count(*) FILTER (WHERE r.eligible) AS eligible_discharge_count,
       count(*) FILTER (WHERE r.readmitted) AS readmitted_discharge_count
FROM pg_temp.stg_encounters e
JOIN pg_temp.expected_readmission_outcomes r USING (encounter_id)
LEFT JOIN pg_temp.stg_specialties ss USING (specialty_id)
LEFT JOIN reporting.dim_specialty s ON s.specialty_id = ss.specialty_id GROUP BY 1;
CREATE OR REPLACE TEMP VIEW expected_revenue AS
SELECT coalesce(to_char(date_trunc('month', b.billed_at), 'YYYYMMDD')::integer, 0) AS month_key,
       coalesce(s.specialty_key, 0) AS specialty_key, count(*) AS billing_record_count,
       sum(b.charge_amount) AS total_charges, sum(b.paid_amount) AS total_paid
FROM pg_temp.stg_billing b
LEFT JOIN pg_temp.stg_encounters e USING (encounter_id)
LEFT JOIN pg_temp.stg_specialties ss USING (specialty_id)
LEFT JOIN reporting.dim_specialty s ON s.specialty_id = ss.specialty_id GROUP BY 1, 2;

-- Only aggregate quality evidence leaves the database through the logger.
CREATE OR REPLACE TEMP VIEW refresh_quality AS
SELECT 'diagnosis_description_conflicts'::text AS metric, count(*) AS issue_count
FROM pg_temp.diagnosis_labels WHERE conflict
UNION ALL SELECT 'procedure_description_conflicts', count(*) FROM pg_temp.procedure_labels WHERE conflict
UNION ALL SELECT 'diagnosis_missing_codes', count(*) FROM pg_temp.stg_diagnoses WHERE coalesce(btrim(icd10_code), '') = ''
UNION ALL SELECT 'procedure_missing_codes', count(*) FROM pg_temp.stg_procedures WHERE coalesce(btrim(cpt_code), '') = ''
UNION ALL SELECT 'diagnosis_unmatched_encounters', count(*) FROM pg_temp.stg_diagnoses s
    WHERE NOT EXISTS (SELECT 1 FROM pg_temp.stg_encounters e WHERE e.encounter_id = s.encounter_id)
UNION ALL SELECT 'procedure_unmatched_encounters', count(*) FROM pg_temp.stg_procedures s
    WHERE NOT EXISTS (SELECT 1 FROM pg_temp.stg_encounters e WHERE e.encounter_id = s.encounter_id)
UNION ALL SELECT 'billing_missing_charges', count(*) FROM reporting.fact_billing WHERE charge_amount IS NULL
UNION ALL SELECT 'billing_missing_payments', count(*) FROM reporting.fact_billing WHERE paid_amount IS NULL
UNION ALL SELECT 'billing_negative_charges', count(*) FROM reporting.fact_billing WHERE charge_amount < 0
UNION ALL SELECT 'billing_payments_exceed_charges', count(*) FROM reporting.fact_billing WHERE paid_amount > charge_amount
UNION ALL SELECT 'billing_unmatched_encounters', count(*) FROM reporting.fact_billing WHERE encounter_key IS NULL
UNION ALL SELECT 'encounter_unresolved_patients', count(*) FROM reporting.fact_encounter WHERE patient_key IS NULL
UNION ALL SELECT 'encounter_unresolved_provider_versions', count(*) FROM reporting.fact_encounter WHERE provider_key IS NULL
UNION ALL SELECT 'encounter_unknown_specialties', count(*) FROM reporting.fact_encounter WHERE specialty_key = 0
UNION ALL SELECT 'encounter_unknown_visit_types', count(*) FROM reporting.fact_encounter WHERE visit_type_key = 0;
