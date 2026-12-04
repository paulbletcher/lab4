-- Executed only by refresh_reporting.py inside its locked reporting transaction.
-- Session-local source projections: never create staging objects in clinical.
-- Patients deliberately contain identifiers only. No staging data goes to disk
-- through the Python client or survives transaction completion.
CREATE TEMP TABLE stg_specialties (
    specialty_id integer PRIMARY KEY, specialty_name text
) ON COMMIT DROP;
CREATE TEMP TABLE stg_departments (
    department_id integer PRIMARY KEY, department_name text,
    hospital_id integer, hospital_name text
) ON COMMIT DROP;
CREATE TEMP TABLE stg_providers (
    provider_id integer PRIMARY KEY, full_name text, department_id integer,
    npi text, active boolean, hired_at date
) ON COMMIT DROP;
CREATE TEMP TABLE stg_patients (patient_id integer PRIMARY KEY) ON COMMIT DROP;
CREATE TEMP TABLE stg_encounters (
    encounter_id integer PRIMARY KEY, patient_id integer, provider_id integer,
    department_id integer, visit_type text, admission_date date,
    discharge_date date, admission_source text, discharge_disposition text,
    specialty_id integer
) ON COMMIT DROP;
CREATE TEMP TABLE stg_diagnoses (
    diagnosis_id integer PRIMARY KEY, encounter_id integer,
    icd10_code text, icd10_description text
) ON COMMIT DROP;
CREATE TEMP TABLE stg_procedures (
    procedure_id integer PRIMARY KEY, encounter_id integer,
    cpt_code text, cpt_description text
) ON COMMIT DROP;
CREATE TEMP TABLE stg_billing (
    billing_id integer PRIMARY KEY, encounter_id integer,
    charge_amount numeric(12,2), payer_type text, billed_at date,
    paid_amount numeric(12,2), payment_status text
) ON COMMIT DROP;
CREATE TEMP TABLE refresh_context (snapshot_at timestamptz NOT NULL) ON COMMIT DROP;

-- Retain identifiers before DELETE/INSERT so surviving facts keep their keys.
CREATE TEMP TABLE old_encounter_keys ON COMMIT DROP AS
SELECT encounter_id, encounter_key FROM reporting.fact_encounter;
CREATE UNIQUE INDEX ON old_encounter_keys (encounter_id);
CREATE TEMP TABLE old_billing_keys ON COMMIT DROP AS
SELECT billing_id, billing_key FROM reporting.fact_billing;
CREATE UNIQUE INDEX ON old_billing_keys (billing_id);
