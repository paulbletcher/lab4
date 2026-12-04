-- DE04 Phase 2 Task 3: aggregate-only source data quality investigation.
-- Run with psql -X -qAt -v ON_ERROR_STOP=1 -U healthtech_admin -d healthtech.
-- Existing relationship/normalization checks are referenced in the findings;
-- only the four outstanding relationships are reimplemented here.
-- No patient/provider identifiers, names, DOBs or individual amounts are output.
-- All transformations below are comparisons only, never source corrections.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SELECT current_database() = 'healthtech'
   AND current_setting('transaction_read_only') = 'on'
   AND (SELECT count(*) FROM information_schema.tables
        WHERE table_schema='clinical' AND table_type='BASE TABLE')=8 AS target_ok
\gset
\if :target_ok
\else
  \echo 'ERROR: expected original healthtech database, eight clinical tables and READ ONLY transaction.'
  \quit 3
\endif

-- DQ00_environment: Identity and available history/audit structures; no settings changed.
SELECT json_build_object('check','DQ00_environment','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT current_database() AS database, current_setting('server_version') AS server_version,
 current_setting('transaction_read_only') AS transaction_read_only,
 current_setting('transaction_isolation') AS isolation, clock_timestamp() AS measured_at,
 (SELECT count(*) FROM pg_constraint WHERE connamespace='clinical'::regnamespace AND contype='f') AS foreign_keys,
 (SELECT count(*) FROM pg_indexes WHERE schemaname='clinical') AS indexes,
 (SELECT json_agg(table_schema||'.'||table_name ORDER BY table_schema,table_name)
  FROM information_schema.tables WHERE table_schema NOT IN ('information_schema','pg_catalog')) AS user_relations,
 (SELECT json_agg(trigger_name ORDER BY trigger_name) FROM information_schema.triggers
  WHERE trigger_schema='clinical') AS user_triggers,
 (SELECT json_agg(column_name ORDER BY column_name) FROM information_schema.columns
  WHERE table_schema='clinical' AND table_name='providers') AS provider_columns
) AS q;

-- DQ00_source_before: Snapshot row counts and ordered whole-table content digests.
SELECT json_build_object('check','DQ00_source_before','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT 'specialties' AS table_name, count(*) AS rows, md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY specialty_id)) AS content_digest FROM clinical.specialties t
UNION ALL
SELECT 'departments' AS table_name, count(*) AS rows, md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY department_id)) AS content_digest FROM clinical.departments t
UNION ALL
SELECT 'providers' AS table_name, count(*) AS rows, md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY provider_id)) AS content_digest FROM clinical.providers t
UNION ALL
SELECT 'patients' AS table_name, count(*) AS rows, md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY patient_id)) AS content_digest FROM clinical.patients t
UNION ALL
SELECT 'encounters' AS table_name, count(*) AS rows, md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY encounter_id)) AS content_digest FROM clinical.encounters t
UNION ALL
SELECT 'diagnoses' AS table_name, count(*) AS rows, md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY diagnosis_id)) AS content_digest FROM clinical.diagnoses t
UNION ALL
SELECT 'procedures' AS table_name, count(*) AS rows, md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY procedure_id)) AS content_digest FROM clinical.procedures t
UNION ALL
SELECT 'billing' AS table_name, count(*) AS rows, md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY billing_id)) AS content_digest FROM clinical.billing t
) AS q;

-- DQ01_remaining_relationships: Disjoint valid, NULL and orphan categories.
SELECT json_build_object('check','DQ01_remaining_relationships','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT 'encounters.department_id -> departments.department_id' AS relationship,count(*) AS total, count(*) FILTER(WHERE c.department_id IS NULL) AS null_refs,count(*) FILTER(WHERE c.department_id IS NOT NULL AND p.department_id IS NULL) AS orphan_refs,count(p.department_id) AS valid_refs FROM clinical.encounters c LEFT JOIN clinical.departments p ON c.department_id=p.department_id
UNION ALL
SELECT 'providers.specialty_id -> specialties.specialty_id' AS relationship,count(*) AS total, count(*) FILTER(WHERE c.specialty_id IS NULL) AS null_refs,count(*) FILTER(WHERE c.specialty_id IS NOT NULL AND p.specialty_id IS NULL) AS orphan_refs,count(p.specialty_id) AS valid_refs FROM clinical.providers c LEFT JOIN clinical.specialties p ON c.specialty_id=p.specialty_id
UNION ALL
SELECT 'providers.department_id -> departments.department_id' AS relationship,count(*) AS total, count(*) FILTER(WHERE c.department_id IS NULL) AS null_refs,count(*) FILTER(WHERE c.department_id IS NOT NULL AND p.department_id IS NULL) AS orphan_refs,count(p.department_id) AS valid_refs FROM clinical.providers c LEFT JOIN clinical.departments p ON c.department_id=p.department_id
UNION ALL
SELECT 'procedures.provider_id -> providers.provider_id' AS relationship,count(*) AS total, count(*) FILTER(WHERE c.provider_id IS NULL) AS null_refs,count(*) FILTER(WHERE c.provider_id IS NOT NULL AND p.provider_id IS NULL) AS orphan_refs,count(p.provider_id) AS valid_refs FROM clinical.procedures c LEFT JOIN clinical.providers p ON c.provider_id=p.provider_id
) AS q;

-- DQ02_missing_values: One consolidated inventory; NULL/empty/whitespace disjoint. Existing code/hospital completeness results are reconciled, not separate repeat checks.
SELECT json_build_object('check','DQ02_missing_values','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT 'specialties' AS table_name, v.column_name, count(*) AS total, count(*) FILTER(WHERE v.val IS NULL) AS nulls, count(*) FILTER(WHERE v.is_text AND v.val='') AS empty_strings, count(*) FILTER(WHERE v.is_text AND v.val<>'' AND v.val ~ '^[[:space:]]+$') AS whitespace_only, count(*) FILTER(WHERE v.is_text AND v.val !~ '^[[:space:]]*$' AND v.val ~ '(^[[:space:]])|([[:space:]]$)') AS padded_nonblank FROM clinical.specialties CROSS JOIN LATERAL (VALUES
 ('specialty_id', specialty_id::text, false),
 ('specialty_name', specialty_name::text, true)) v(column_name,val,is_text) GROUP BY v.column_name
UNION ALL
SELECT 'departments' AS table_name, v.column_name, count(*) AS total, count(*) FILTER(WHERE v.val IS NULL) AS nulls, count(*) FILTER(WHERE v.is_text AND v.val='') AS empty_strings, count(*) FILTER(WHERE v.is_text AND v.val<>'' AND v.val ~ '^[[:space:]]+$') AS whitespace_only, count(*) FILTER(WHERE v.is_text AND v.val !~ '^[[:space:]]*$' AND v.val ~ '(^[[:space:]])|([[:space:]]$)') AS padded_nonblank FROM clinical.departments CROSS JOIN LATERAL (VALUES
 ('department_id', department_id::text, false),
 ('department_name', department_name::text, true),
 ('hospital_id', hospital_id::text, false),
 ('hospital_name', hospital_name::text, true)) v(column_name,val,is_text) GROUP BY v.column_name
UNION ALL
SELECT 'providers' AS table_name, v.column_name, count(*) AS total, count(*) FILTER(WHERE v.val IS NULL) AS nulls, count(*) FILTER(WHERE v.is_text AND v.val='') AS empty_strings, count(*) FILTER(WHERE v.is_text AND v.val<>'' AND v.val ~ '^[[:space:]]+$') AS whitespace_only, count(*) FILTER(WHERE v.is_text AND v.val !~ '^[[:space:]]*$' AND v.val ~ '(^[[:space:]])|([[:space:]]$)') AS padded_nonblank FROM clinical.providers CROSS JOIN LATERAL (VALUES
 ('provider_id', provider_id::text, false),
 ('full_name', full_name::text, true),
 ('specialty_id', specialty_id::text, false),
 ('department_id', department_id::text, false),
 ('npi', npi::text, true),
 ('active', active::text, false),
 ('hired_at', hired_at::text, false)) v(column_name,val,is_text) GROUP BY v.column_name
UNION ALL
SELECT 'patients' AS table_name, v.column_name, count(*) AS total, count(*) FILTER(WHERE v.val IS NULL) AS nulls, count(*) FILTER(WHERE v.is_text AND v.val='') AS empty_strings, count(*) FILTER(WHERE v.is_text AND v.val<>'' AND v.val ~ '^[[:space:]]+$') AS whitespace_only, count(*) FILTER(WHERE v.is_text AND v.val !~ '^[[:space:]]*$' AND v.val ~ '(^[[:space:]])|([[:space:]]$)') AS padded_nonblank FROM clinical.patients CROSS JOIN LATERAL (VALUES
 ('patient_id', patient_id::text, false),
 ('first_name', first_name::text, true),
 ('last_name', last_name::text, true),
 ('date_of_birth', date_of_birth::text, false),
 ('sex', sex::text, true),
 ('city', city::text, true),
 ('region', region::text, true),
 ('registered_at', registered_at::text, false)) v(column_name,val,is_text) GROUP BY v.column_name
UNION ALL
SELECT 'encounters' AS table_name, v.column_name, count(*) AS total, count(*) FILTER(WHERE v.val IS NULL) AS nulls, count(*) FILTER(WHERE v.is_text AND v.val='') AS empty_strings, count(*) FILTER(WHERE v.is_text AND v.val<>'' AND v.val ~ '^[[:space:]]+$') AS whitespace_only, count(*) FILTER(WHERE v.is_text AND v.val !~ '^[[:space:]]*$' AND v.val ~ '(^[[:space:]])|([[:space:]]$)') AS padded_nonblank FROM clinical.encounters CROSS JOIN LATERAL (VALUES
 ('encounter_id', encounter_id::text, false),
 ('patient_id', patient_id::text, false),
 ('provider_id', provider_id::text, false),
 ('department_id', department_id::text, false),
 ('visit_type', visit_type::text, true),
 ('admission_date', admission_date::text, false),
 ('discharge_date', discharge_date::text, false),
 ('admission_source', admission_source::text, true),
 ('discharge_disposition', discharge_disposition::text, true),
 ('specialty_id', specialty_id::text, false)) v(column_name,val,is_text) GROUP BY v.column_name
UNION ALL
SELECT 'diagnoses' AS table_name, v.column_name, count(*) AS total, count(*) FILTER(WHERE v.val IS NULL) AS nulls, count(*) FILTER(WHERE v.is_text AND v.val='') AS empty_strings, count(*) FILTER(WHERE v.is_text AND v.val<>'' AND v.val ~ '^[[:space:]]+$') AS whitespace_only, count(*) FILTER(WHERE v.is_text AND v.val !~ '^[[:space:]]*$' AND v.val ~ '(^[[:space:]])|([[:space:]]$)') AS padded_nonblank FROM clinical.diagnoses CROSS JOIN LATERAL (VALUES
 ('diagnosis_id', diagnosis_id::text, false),
 ('encounter_id', encounter_id::text, false),
 ('icd10_code', icd10_code::text, true),
 ('icd10_description', icd10_description::text, true),
 ('is_primary', is_primary::text, false),
 ('diagnosed_at', diagnosed_at::text, false)) v(column_name,val,is_text) GROUP BY v.column_name
UNION ALL
SELECT 'procedures' AS table_name, v.column_name, count(*) AS total, count(*) FILTER(WHERE v.val IS NULL) AS nulls, count(*) FILTER(WHERE v.is_text AND v.val='') AS empty_strings, count(*) FILTER(WHERE v.is_text AND v.val<>'' AND v.val ~ '^[[:space:]]+$') AS whitespace_only, count(*) FILTER(WHERE v.is_text AND v.val !~ '^[[:space:]]*$' AND v.val ~ '(^[[:space:]])|([[:space:]]$)') AS padded_nonblank FROM clinical.procedures CROSS JOIN LATERAL (VALUES
 ('procedure_id', procedure_id::text, false),
 ('encounter_id', encounter_id::text, false),
 ('cpt_code', cpt_code::text, true),
 ('cpt_description', cpt_description::text, true),
 ('performed_at', performed_at::text, false),
 ('provider_id', provider_id::text, false)) v(column_name,val,is_text) GROUP BY v.column_name
UNION ALL
SELECT 'billing' AS table_name, v.column_name, count(*) AS total, count(*) FILTER(WHERE v.val IS NULL) AS nulls, count(*) FILTER(WHERE v.is_text AND v.val='') AS empty_strings, count(*) FILTER(WHERE v.is_text AND v.val<>'' AND v.val ~ '^[[:space:]]+$') AS whitespace_only, count(*) FILTER(WHERE v.is_text AND v.val !~ '^[[:space:]]*$' AND v.val ~ '(^[[:space:]])|([[:space:]]$)') AS padded_nonblank FROM clinical.billing CROSS JOIN LATERAL (VALUES
 ('billing_id', billing_id::text, false),
 ('encounter_id', encounter_id::text, false),
 ('charge_amount', charge_amount::text, false),
 ('payer_type', payer_type::text, true),
 ('billed_at', billed_at::text, false),
 ('paid_amount', paid_amount::text, false),
 ('payment_status', payment_status::text, true)) v(column_name,val,is_text) GROUP BY v.column_name
) AS q;

-- DQ03_duplicate_candidates: Exact complete-key matches; no grouping keys exported. Candidates are not confirmed business duplicates.
SELECT json_build_object('check','DQ03_duplicate_candidates','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT 'providers_npi' AS candidate_rule,(SELECT count(*) FROM clinical.providers) AS total,(SELECT count(*) FROM clinical.providers WHERE NOT (npi IS NOT NULL AND npi::text !~ '^[[:space:]]*$')) AS incomplete_key_rows,count(*) FILTER(WHERE n>1) AS candidate_groups,COALESCE(sum(n) FILTER(WHERE n>1),0) AS rows_in_candidate_groups,COALESCE(sum(n-1) FILTER(WHERE n>1),0) AS excess_rows FROM (SELECT count(*) AS n FROM clinical.providers WHERE npi IS NOT NULL AND npi::text !~ '^[[:space:]]*$' GROUP BY npi) g
UNION ALL
SELECT 'patients_core_demographics' AS candidate_rule,(SELECT count(*) FROM clinical.patients) AS total,(SELECT count(*) FROM clinical.patients WHERE NOT (first_name IS NOT NULL AND first_name::text !~ '^[[:space:]]*$' AND last_name IS NOT NULL AND last_name::text !~ '^[[:space:]]*$' AND date_of_birth IS NOT NULL AND date_of_birth::text !~ '^[[:space:]]*$' AND sex IS NOT NULL AND sex::text !~ '^[[:space:]]*$')) AS incomplete_key_rows,count(*) FILTER(WHERE n>1) AS candidate_groups,COALESCE(sum(n) FILTER(WHERE n>1),0) AS rows_in_candidate_groups,COALESCE(sum(n-1) FILTER(WHERE n>1),0) AS excess_rows FROM (SELECT count(*) AS n FROM clinical.patients WHERE first_name IS NOT NULL AND first_name::text !~ '^[[:space:]]*$' AND last_name IS NOT NULL AND last_name::text !~ '^[[:space:]]*$' AND date_of_birth IS NOT NULL AND date_of_birth::text !~ '^[[:space:]]*$' AND sex IS NOT NULL AND sex::text !~ '^[[:space:]]*$' GROUP BY first_name,last_name,date_of_birth,sex) g
UNION ALL
SELECT 'patients_demographics_location' AS candidate_rule,(SELECT count(*) FROM clinical.patients) AS total,(SELECT count(*) FROM clinical.patients WHERE NOT (first_name IS NOT NULL AND first_name::text !~ '^[[:space:]]*$' AND last_name IS NOT NULL AND last_name::text !~ '^[[:space:]]*$' AND date_of_birth IS NOT NULL AND date_of_birth::text !~ '^[[:space:]]*$' AND sex IS NOT NULL AND sex::text !~ '^[[:space:]]*$' AND city IS NOT NULL AND city::text !~ '^[[:space:]]*$' AND region IS NOT NULL AND region::text !~ '^[[:space:]]*$')) AS incomplete_key_rows,count(*) FILTER(WHERE n>1) AS candidate_groups,COALESCE(sum(n) FILTER(WHERE n>1),0) AS rows_in_candidate_groups,COALESCE(sum(n-1) FILTER(WHERE n>1),0) AS excess_rows FROM (SELECT count(*) AS n FROM clinical.patients WHERE first_name IS NOT NULL AND first_name::text !~ '^[[:space:]]*$' AND last_name IS NOT NULL AND last_name::text !~ '^[[:space:]]*$' AND date_of_birth IS NOT NULL AND date_of_birth::text !~ '^[[:space:]]*$' AND sex IS NOT NULL AND sex::text !~ '^[[:space:]]*$' AND city IS NOT NULL AND city::text !~ '^[[:space:]]*$' AND region IS NOT NULL AND region::text !~ '^[[:space:]]*$' GROUP BY first_name,last_name,date_of_birth,sex,city,region) g
UNION ALL
SELECT 'encounters_business_key' AS candidate_rule,(SELECT count(*) FROM clinical.encounters) AS total,(SELECT count(*) FROM clinical.encounters WHERE NOT (patient_id IS NOT NULL AND patient_id::text !~ '^[[:space:]]*$' AND provider_id IS NOT NULL AND provider_id::text !~ '^[[:space:]]*$' AND admission_date IS NOT NULL AND admission_date::text !~ '^[[:space:]]*$' AND discharge_date IS NOT NULL AND discharge_date::text !~ '^[[:space:]]*$' AND visit_type IS NOT NULL AND visit_type::text !~ '^[[:space:]]*$')) AS incomplete_key_rows,count(*) FILTER(WHERE n>1) AS candidate_groups,COALESCE(sum(n) FILTER(WHERE n>1),0) AS rows_in_candidate_groups,COALESCE(sum(n-1) FILTER(WHERE n>1),0) AS excess_rows FROM (SELECT count(*) AS n FROM clinical.encounters WHERE patient_id IS NOT NULL AND patient_id::text !~ '^[[:space:]]*$' AND provider_id IS NOT NULL AND provider_id::text !~ '^[[:space:]]*$' AND admission_date IS NOT NULL AND admission_date::text !~ '^[[:space:]]*$' AND discharge_date IS NOT NULL AND discharge_date::text !~ '^[[:space:]]*$' AND visit_type IS NOT NULL AND visit_type::text !~ '^[[:space:]]*$' GROUP BY patient_id,provider_id,admission_date,discharge_date,visit_type) g
UNION ALL
SELECT 'diagnoses_business_key' AS candidate_rule,(SELECT count(*) FROM clinical.diagnoses) AS total,(SELECT count(*) FROM clinical.diagnoses WHERE NOT (encounter_id IS NOT NULL AND encounter_id::text !~ '^[[:space:]]*$' AND icd10_code IS NOT NULL AND icd10_code::text !~ '^[[:space:]]*$' AND diagnosed_at IS NOT NULL AND diagnosed_at::text !~ '^[[:space:]]*$')) AS incomplete_key_rows,count(*) FILTER(WHERE n>1) AS candidate_groups,COALESCE(sum(n) FILTER(WHERE n>1),0) AS rows_in_candidate_groups,COALESCE(sum(n-1) FILTER(WHERE n>1),0) AS excess_rows FROM (SELECT count(*) AS n FROM clinical.diagnoses WHERE encounter_id IS NOT NULL AND encounter_id::text !~ '^[[:space:]]*$' AND icd10_code IS NOT NULL AND icd10_code::text !~ '^[[:space:]]*$' AND diagnosed_at IS NOT NULL AND diagnosed_at::text !~ '^[[:space:]]*$' GROUP BY encounter_id,icd10_code,diagnosed_at) g
UNION ALL
SELECT 'procedures_business_key' AS candidate_rule,(SELECT count(*) FROM clinical.procedures) AS total,(SELECT count(*) FROM clinical.procedures WHERE NOT (encounter_id IS NOT NULL AND encounter_id::text !~ '^[[:space:]]*$' AND cpt_code IS NOT NULL AND cpt_code::text !~ '^[[:space:]]*$' AND performed_at IS NOT NULL AND performed_at::text !~ '^[[:space:]]*$' AND provider_id IS NOT NULL AND provider_id::text !~ '^[[:space:]]*$')) AS incomplete_key_rows,count(*) FILTER(WHERE n>1) AS candidate_groups,COALESCE(sum(n) FILTER(WHERE n>1),0) AS rows_in_candidate_groups,COALESCE(sum(n-1) FILTER(WHERE n>1),0) AS excess_rows FROM (SELECT count(*) AS n FROM clinical.procedures WHERE encounter_id IS NOT NULL AND encounter_id::text !~ '^[[:space:]]*$' AND cpt_code IS NOT NULL AND cpt_code::text !~ '^[[:space:]]*$' AND performed_at IS NOT NULL AND performed_at::text !~ '^[[:space:]]*$' AND provider_id IS NOT NULL AND provider_id::text !~ '^[[:space:]]*$' GROUP BY encounter_id,cpt_code,performed_at,provider_id) g
UNION ALL
SELECT 'billing_business_key' AS candidate_rule,(SELECT count(*) FROM clinical.billing) AS total,(SELECT count(*) FROM clinical.billing WHERE NOT (encounter_id IS NOT NULL AND encounter_id::text !~ '^[[:space:]]*$' AND billed_at IS NOT NULL AND billed_at::text !~ '^[[:space:]]*$' AND charge_amount IS NOT NULL AND charge_amount::text !~ '^[[:space:]]*$' AND paid_amount IS NOT NULL AND paid_amount::text !~ '^[[:space:]]*$' AND payer_type IS NOT NULL AND payer_type::text !~ '^[[:space:]]*$')) AS incomplete_key_rows,count(*) FILTER(WHERE n>1) AS candidate_groups,COALESCE(sum(n) FILTER(WHERE n>1),0) AS rows_in_candidate_groups,COALESCE(sum(n-1) FILTER(WHERE n>1),0) AS excess_rows FROM (SELECT count(*) AS n FROM clinical.billing WHERE encounter_id IS NOT NULL AND encounter_id::text !~ '^[[:space:]]*$' AND billed_at IS NOT NULL AND billed_at::text !~ '^[[:space:]]*$' AND charge_amount IS NOT NULL AND charge_amount::text !~ '^[[:space:]]*$' AND paid_amount IS NOT NULL AND paid_amount::text !~ '^[[:space:]]*$' AND payer_type IS NOT NULL AND payer_type::text !~ '^[[:space:]]*$' GROUP BY encounter_id,billed_at,charge_amount,paid_amount,payer_type) g
) AS q;

-- DQ04_categories: Only non-identifying categories; casing/edge whitespace comparison is exploratory, no spelling dictionary invented.
SELECT json_build_object('check','DQ04_categories','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT 'patients.sex' AS field,sex::text AS raw_value, lower(regexp_replace(sex::text,'^[[:space:]]+|[[:space:]]+$','','g')) AS comparison_value,count(*) AS records FROM clinical.patients GROUP BY sex
UNION ALL
SELECT 'encounters.visit_type' AS field,visit_type::text AS raw_value, lower(regexp_replace(visit_type::text,'^[[:space:]]+|[[:space:]]+$','','g')) AS comparison_value,count(*) AS records FROM clinical.encounters GROUP BY visit_type
UNION ALL
SELECT 'encounters.admission_source' AS field,admission_source::text AS raw_value, lower(regexp_replace(admission_source::text,'^[[:space:]]+|[[:space:]]+$','','g')) AS comparison_value,count(*) AS records FROM clinical.encounters GROUP BY admission_source
UNION ALL
SELECT 'encounters.discharge_disposition' AS field,discharge_disposition::text AS raw_value, lower(regexp_replace(discharge_disposition::text,'^[[:space:]]+|[[:space:]]+$','','g')) AS comparison_value,count(*) AS records FROM clinical.encounters GROUP BY discharge_disposition
UNION ALL
SELECT 'billing.payer_type' AS field,payer_type::text AS raw_value, lower(regexp_replace(payer_type::text,'^[[:space:]]+|[[:space:]]+$','','g')) AS comparison_value,count(*) AS records FROM clinical.billing GROUP BY payer_type
UNION ALL
SELECT 'billing.payment_status' AS field,payment_status::text AS raw_value, lower(regexp_replace(payment_status::text,'^[[:space:]]+|[[:space:]]+$','','g')) AS comparison_value,count(*) AS records FROM clinical.billing GROUP BY payment_status
UNION ALL
SELECT 'providers.active' AS field,active::text AS raw_value, lower(regexp_replace(active::text,'^[[:space:]]+|[[:space:]]+$','','g')) AS comparison_value,count(*) AS records FROM clinical.providers GROUP BY active
UNION ALL
SELECT 'patients.region' AS field,region::text AS raw_value, lower(regexp_replace(region::text,'^[[:space:]]+|[[:space:]]+$','','g')) AS comparison_value,count(*) AS records FROM clinical.patients GROUP BY region
UNION ALL
SELECT 'specialties.specialty_name' AS field,specialty_name::text AS raw_value, lower(regexp_replace(specialty_name::text,'^[[:space:]]+|[[:space:]]+$','','g')) AS comparison_value,count(*) AS records FROM clinical.specialties GROUP BY specialty_name
UNION ALL
SELECT 'departments.department_name' AS field,department_name::text AS raw_value, lower(regexp_replace(department_name::text,'^[[:space:]]+|[[:space:]]+$','','g')) AS comparison_value,count(*) AS records FROM clinical.departments GROUP BY department_name
) AS q;

-- DQ04_code_variants: Punctuation/case-insensitive candidate families; not proof of medical equivalence or valid codes.
SELECT json_build_object('check','DQ04_code_variants','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT 'diagnoses.icd10_code' AS field,upper(regexp_replace(icd10_code,'[^[:alnum:]]','','g')) AS comparison_code,count(DISTINCT icd10_code) AS raw_variants,count(*) AS records,json_agg(DISTINCT icd10_code) AS raw_codes FROM clinical.diagnoses WHERE icd10_code IS NOT NULL AND icd10_code !~ '^[[:space:]]*$' GROUP BY upper(regexp_replace(icd10_code,'[^[:alnum:]]','','g'))
UNION ALL
SELECT 'procedures.cpt_code' AS field,upper(regexp_replace(cpt_code,'[^[:alnum:]]','','g')) AS comparison_code,count(DISTINCT cpt_code) AS raw_variants,count(*) AS records,json_agg(DISTINCT cpt_code) AS raw_codes FROM clinical.procedures WHERE cpt_code IS NOT NULL AND cpt_code !~ '^[[:space:]]*$' GROUP BY upper(regexp_replace(cpt_code,'[^[:alnum:]]','','g'))
) AS q;

-- DQ05_date_boundaries: Establish actual dataset bounds before temporal interpretation; no today-based rule.
SELECT json_build_object('check','DQ05_date_boundaries','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT 'encounters.admission_date' AS field,count(*) AS total,count(admission_date) AS recorded,min(admission_date) AS earliest,max(admission_date) AS latest FROM clinical.encounters
UNION ALL
SELECT 'encounters.discharge_date' AS field,count(*) AS total,count(discharge_date) AS recorded,min(discharge_date) AS earliest,max(discharge_date) AS latest FROM clinical.encounters
UNION ALL
SELECT 'diagnoses.diagnosed_at' AS field,count(*) AS total,count(diagnosed_at) AS recorded,min(diagnosed_at) AS earliest,max(diagnosed_at) AS latest FROM clinical.diagnoses
UNION ALL
SELECT 'procedures.performed_at' AS field,count(*) AS total,count(performed_at) AS recorded,min(performed_at) AS earliest,max(performed_at) AS latest FROM clinical.procedures
UNION ALL
SELECT 'billing.billed_at' AS field,count(*) AS total,count(billed_at) AS recorded,min(billed_at) AS earliest,max(billed_at) AS latest FROM clinical.billing
UNION ALL
SELECT 'patients.registered_at' AS field,count(*) AS total,count(registered_at) AS recorded,min(registered_at) AS earliest,max(registered_at) AS latest FROM clinical.patients
UNION ALL
SELECT 'providers.hired_at' AS field,count(*) AS total,count(hired_at) AS recorded,min(hired_at) AS earliest,max(hired_at) AS latest FROM clinical.providers
) AS q;

-- DQ05_date_integrity: Chronology flags; incomplete comparisons excluded explicitly. Flags can overlap.
SELECT json_build_object('check','DQ05_date_integrity','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT 'discharge_before_admission' AS rule,count(*) AS total_joined,count(*) FILTER(WHERE e.admission_date IS NOT NULL AND e.discharge_date IS NOT NULL) AS comparable,count(*) FILTER(WHERE (e.admission_date IS NOT NULL AND e.discharge_date IS NOT NULL) AND (e.discharge_date<e.admission_date)) AS affected FROM clinical.encounters e
UNION ALL
SELECT 'diagnosis_before_admission' AS rule,count(*) AS total_joined,count(*) FILTER(WHERE d.diagnosed_at IS NOT NULL AND e.admission_date IS NOT NULL) AS comparable,count(*) FILTER(WHERE (d.diagnosed_at IS NOT NULL AND e.admission_date IS NOT NULL) AND (d.diagnosed_at<e.admission_date)) AS affected FROM clinical.diagnoses d JOIN clinical.encounters e ON d.encounter_id=e.encounter_id
UNION ALL
SELECT 'diagnosis_after_discharge' AS rule,count(*) AS total_joined,count(*) FILTER(WHERE d.diagnosed_at IS NOT NULL AND e.discharge_date IS NOT NULL) AS comparable,count(*) FILTER(WHERE (d.diagnosed_at IS NOT NULL AND e.discharge_date IS NOT NULL) AND (d.diagnosed_at>e.discharge_date)) AS affected FROM clinical.diagnoses d JOIN clinical.encounters e ON d.encounter_id=e.encounter_id
UNION ALL
SELECT 'procedure_before_admission' AS rule,count(*) AS total_joined,count(*) FILTER(WHERE d.performed_at IS NOT NULL AND e.admission_date IS NOT NULL) AS comparable,count(*) FILTER(WHERE (d.performed_at IS NOT NULL AND e.admission_date IS NOT NULL) AND (d.performed_at<e.admission_date)) AS affected FROM clinical.procedures d JOIN clinical.encounters e ON d.encounter_id=e.encounter_id
UNION ALL
SELECT 'procedure_after_discharge' AS rule,count(*) AS total_joined,count(*) FILTER(WHERE d.performed_at IS NOT NULL AND e.discharge_date IS NOT NULL) AS comparable,count(*) FILTER(WHERE (d.performed_at IS NOT NULL AND e.discharge_date IS NOT NULL) AND (d.performed_at>e.discharge_date)) AS affected FROM clinical.procedures d JOIN clinical.encounters e ON d.encounter_id=e.encounter_id
UNION ALL
SELECT 'billing_before_admission' AS rule,count(*) AS total_joined,count(*) FILTER(WHERE b.billed_at IS NOT NULL AND e.admission_date IS NOT NULL) AS comparable,count(*) FILTER(WHERE (b.billed_at IS NOT NULL AND e.admission_date IS NOT NULL) AND (b.billed_at<e.admission_date)) AS affected FROM clinical.billing b JOIN clinical.encounters e ON b.encounter_id=e.encounter_id
UNION ALL
SELECT 'encounter_before_provider_hire' AS rule,count(*) AS total_joined,count(*) FILTER(WHERE e.admission_date IS NOT NULL AND p.hired_at IS NOT NULL) AS comparable,count(*) FILTER(WHERE (e.admission_date IS NOT NULL AND p.hired_at IS NOT NULL) AND (e.admission_date<p.hired_at)) AS affected FROM clinical.encounters e JOIN clinical.providers p ON e.provider_id=p.provider_id
UNION ALL
SELECT 'procedure_before_provider_hire' AS rule,count(*) AS total_joined,count(*) FILTER(WHERE d.performed_at IS NOT NULL AND p.hired_at IS NOT NULL) AS comparable,count(*) FILTER(WHERE (d.performed_at IS NOT NULL AND p.hired_at IS NOT NULL) AND (d.performed_at<p.hired_at)) AS affected FROM clinical.procedures d JOIN clinical.providers p ON d.provider_id=p.provider_id
UNION ALL
SELECT 'registration_before_birth' AS rule,count(*) AS total_joined,count(*) FILTER(WHERE p.registered_at IS NOT NULL AND p.date_of_birth IS NOT NULL) AS comparable,count(*) FILTER(WHERE (p.registered_at IS NOT NULL AND p.date_of_birth IS NOT NULL) AND (p.registered_at<p.date_of_birth)) AS affected FROM clinical.patients p
UNION ALL
SELECT 'encounter_before_birth' AS rule,count(*) AS total_joined,count(*) FILTER(WHERE e.admission_date IS NOT NULL AND p.date_of_birth IS NOT NULL) AS comparable,count(*) FILTER(WHERE (e.admission_date IS NOT NULL AND p.date_of_birth IS NOT NULL) AND (e.admission_date<p.date_of_birth)) AS affected FROM clinical.encounters e JOIN clinical.patients p ON e.patient_id=p.patient_id
UNION ALL
SELECT 'encounter_before_registration' AS rule,count(*) AS total_joined,count(*) FILTER(WHERE e.admission_date IS NOT NULL AND p.registered_at IS NOT NULL) AS comparable,count(*) FILTER(WHERE (e.admission_date IS NOT NULL AND p.registered_at IS NOT NULL) AND (e.admission_date<p.registered_at)) AS affected FROM clinical.encounters e JOIN clinical.patients p ON e.patient_id=p.patient_id
) AS q;

-- DQ05_readmission_exclusions: Disjoint priority waterfall reproduces original eligibility; reasons are not additive with other flags.
SELECT json_build_object('check','DQ05_readmission_exclusions','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
WITH flags AS (
 SELECT e.*,p.patient_id IS NOT NULL AS patient_exists,
 (SELECT max(admission_date) FROM clinical.encounters) AS observation_end
 FROM clinical.encounters e LEFT JOIN clinical.patients p ON e.patient_id=p.patient_id
), reasons AS (
 SELECT CASE WHEN patient_id IS NULL THEN '01_null_patient'
 WHEN NOT patient_exists THEN '02_orphan_patient'
 WHEN admission_date IS NULL THEN '03_null_admission'
 WHEN discharge_date IS NULL THEN '04_null_discharge'
 WHEN discharge_date<admission_date THEN '05_reversed_dates'
 WHEN discharge_date>observation_end-30 THEN '06_insufficient_followup'
 ELSE '07_eligible' END AS first_exclusion_reason
 FROM flags
)
SELECT first_exclusion_reason,count(*) AS records FROM reasons GROUP BY first_exclusion_reason ORDER BY first_exclusion_reason
) AS q;

-- DQ06_billing_flags: Flags are screens, not fraud/errors; negatives may be credits/refunds and positives below charge may be partial payments.
SELECT json_build_object('check','DQ06_billing_flags','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT count(*) AS total,
 count(*) FILTER(WHERE charge_amount IS NULL) AS null_charge,
 count(*) FILTER(WHERE charge_amount<0) AS negative_charge,
 count(*) FILTER(WHERE charge_amount=0) AS zero_charge,
 count(*) FILTER(WHERE paid_amount IS NULL) AS null_payment,
 count(*) FILTER(WHERE paid_amount<0) AS negative_payment,
 count(*) FILTER(WHERE paid_amount=0) AS zero_payment,
 count(*) FILTER(WHERE paid_amount>charge_amount) AS payment_exceeds_charge,
 count(*) FILTER(WHERE charge_amount>0 AND paid_amount>0 AND paid_amount<charge_amount) AS positive_partial_payments,
 count(*) FILTER(WHERE lower(btrim(payment_status))='paid' AND charge_amount>0 AND paid_amount>=0 AND paid_amount<charge_amount) AS paid_label_below_positive_charge,
 count(*) FILTER(WHERE lower(btrim(payment_status))='paid' AND paid_amount IS NULL) AS paid_label_null_payment,
 count(*) FILTER(WHERE charge_amount<0 OR paid_amount<0 OR paid_amount>charge_amount OR charge_amount IS NULL OR paid_amount IS NULL) AS financial_flag_union,
 sum(charge_amount) AS total_charges,sum(paid_amount) AS total_payments,
 sum(charge_amount) FILTER(WHERE charge_amount<0 OR paid_amount<0 OR paid_amount>charge_amount OR charge_amount IS NULL OR paid_amount IS NULL) AS flagged_charges,
 sum(paid_amount) FILTER(WHERE charge_amount<0 OR paid_amount<0 OR paid_amount>charge_amount OR charge_amount IS NULL OR paid_amount IS NULL) AS flagged_payments
FROM clinical.billing
) AS q;

-- DQ06_status_amount_matrix: Mutually exclusive amount classes within raw status; no assumed status lifecycle.
SELECT json_build_object('check','DQ06_status_amount_matrix','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT payment_status,
 CASE WHEN charge_amount IS NULL OR paid_amount IS NULL THEN 'missing_amount'
 WHEN charge_amount<0 OR paid_amount<0 THEN 'negative_or_refund_candidate'
 WHEN paid_amount>charge_amount THEN 'payment_above_charge'
 WHEN charge_amount=0 AND paid_amount=0 THEN 'both_zero'
 WHEN paid_amount=charge_amount THEN 'equal_positive_amounts'
 WHEN paid_amount=0 THEN 'zero_payment_positive_charge'
 ELSE 'positive_partial_payment' END AS amount_class,
 count(*) AS records,sum(charge_amount) AS charges,sum(paid_amount) AS payments
FROM clinical.billing GROUP BY payment_status,amount_class ORDER BY payment_status,amount_class
) AS q;

-- DQ06_amount_distribution: Distribution-only screening of positive charges; global 3*IQR fence is not an approved clinical/financial rule.
SELECT json_build_object('check','DQ06_amount_distribution','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
WITH bounds AS (
 SELECT percentile_cont(0.25) WITHIN GROUP(ORDER BY charge_amount) AS q1,
 percentile_cont(0.75) WITHIN GROUP(ORDER BY charge_amount) AS q3,
 percentile_cont(0.99) WITHIN GROUP(ORDER BY charge_amount) AS p99
 FROM clinical.billing WHERE charge_amount>0
)
SELECT q1,q3,p99,q3+3*(q3-q1) AS exploratory_high_fence,
 (SELECT count(*) FROM clinical.billing WHERE charge_amount>p99) AS above_p99,
 (SELECT count(*) FROM clinical.billing WHERE charge_amount>q3+3*(q3-q1)) AS above_high_fence,
 (SELECT sum(charge_amount) FROM clinical.billing WHERE charge_amount>q3+3*(q3-q1)) AS high_fence_charges
FROM bounds
) AS q;

-- DQ06_billing_attribution: Extend earlier orphan count to disjoint attribution and financial impact without multiplying billing rows.
SELECT json_build_object('check','DQ06_billing_attribution','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT CASE WHEN b.encounter_id IS NULL THEN 'null_encounter'
 WHEN e.encounter_id IS NULL THEN 'orphan_encounter'
 WHEN e.specialty_id IS NULL THEN 'null_specialty'
 WHEN s.specialty_id IS NULL THEN 'orphan_specialty'
 ELSE 'attributable' END AS attribution,
 count(*) AS records,sum(b.charge_amount) AS charges,sum(b.paid_amount) AS payments
FROM clinical.billing b
LEFT JOIN clinical.encounters e ON b.encounter_id=e.encounter_id
LEFT JOIN clinical.specialties s ON e.specialty_id=s.specialty_id
GROUP BY attribution ORDER BY attribution
) AS q;

-- DQ07_encounter_coverage: Aggregate children before joining, preventing diagnosis/procedure/billing fan-out. Missing children may be appropriate.
SELECT json_build_object('check','DQ07_encounter_coverage','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
WITH d AS (
 SELECT encounter_id,count(*) AS diagnoses,count(*) FILTER(WHERE is_primary) AS primary_count,
 count(*) FILTER(WHERE is_primary IS NULL) AS null_primary_flags
 FROM clinical.diagnoses GROUP BY encounter_id
), pr AS (SELECT encounter_id,count(*) AS procedures FROM clinical.procedures GROUP BY encounter_id),
 b AS (SELECT encounter_id,count(*) AS bills FROM clinical.billing GROUP BY encounter_id)
SELECT e.visit_type,count(*) AS encounters,
 count(*) FILTER(WHERE d.encounter_id IS NULL) AS no_diagnoses,
 count(*) FILTER(WHERE pr.encounter_id IS NULL) AS no_procedures,
 count(*) FILTER(WHERE b.encounter_id IS NULL) AS no_billing,
 count(*) FILTER(WHERE d.encounter_id IS NOT NULL AND coalesce(d.primary_count,0)=0) AS diagnoses_but_no_true_primary,
 count(*) FILTER(WHERE d.primary_count>1) AS multiple_primary,
 count(*) FILTER(WHERE d.null_primary_flags>0) AS encounters_with_null_primary_flags,
 count(*) FILTER(WHERE b.bills>1) AS multiple_billing,
 count(*) FILTER(WHERE d.encounter_id IS NULL OR pr.encounter_id IS NULL OR b.encounter_id IS NULL) AS any_coverage_gap
FROM clinical.encounters e
LEFT JOIN d ON e.encounter_id=d.encounter_id LEFT JOIN pr ON e.encounter_id=pr.encounter_id LEFT JOIN b ON e.encounter_id=b.encounter_id
GROUP BY e.visit_type ORDER BY e.visit_type
) AS q;

-- DQ07_provider_consistency: Different performing versus encounter providers may be legitimate.
SELECT json_build_object('check','DQ07_provider_consistency','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT count(*) AS procedures_with_encounter,
 count(*) FILTER(WHERE pr.provider_id IS NOT NULL AND e.provider_id IS NOT NULL) AS comparable,
 count(*) FILTER(WHERE pr.provider_id<>e.provider_id) AS different_recorded_providers,
 count(*) FILTER(WHERE p1.provider_id IS NOT NULL AND p2.provider_id IS NOT NULL AND pr.provider_id<>e.provider_id) AS differences_with_both_providers_valid,
 count(*) FILTER(WHERE pr.provider_id IS NULL OR e.provider_id IS NULL) AS missing_provider_on_either_side
FROM clinical.procedures pr JOIN clinical.encounters e ON pr.encounter_id=e.encounter_id
LEFT JOIN clinical.providers p1 ON pr.provider_id=p1.provider_id
LEFT JOIN clinical.providers p2 ON e.provider_id=p2.provider_id
) AS q;

-- DQ07_parent_activity: Absence of activity within the extract is not itself an error.
SELECT json_build_object('check','DQ07_parent_activity','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT 'patients_without_encounters' AS rule,count(*) AS records FROM clinical.patients p WHERE NOT EXISTS(SELECT 1 FROM clinical.encounters e WHERE e.patient_id=p.patient_id)
UNION ALL SELECT 'providers_without_encounters',count(*) FROM clinical.providers p WHERE NOT EXISTS(SELECT 1 FROM clinical.encounters e WHERE e.provider_id=p.provider_id)
UNION ALL SELECT 'providers_without_procedures',count(*) FROM clinical.providers p WHERE NOT EXISTS(SELECT 1 FROM clinical.procedures pr WHERE pr.provider_id=p.provider_id)
UNION ALL SELECT 'departments_without_encounters',count(*) FROM clinical.departments d WHERE NOT EXISTS(SELECT 1 FROM clinical.encounters e WHERE e.department_id=d.department_id)
) AS q;

-- DQ08_monthly_department_coverage: Reuse/extend hypothesis H06. Encounter department records an event association, not proven provider assignment.
SELECT json_build_object('check','DQ08_monthly_department_coverage','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT date_trunc('month',e.admission_date)::date AS encounter_month,
 count(*) AS encounters,
 count(*) FILTER(WHERE e.department_id IS NULL) AS null_department,
 count(*) FILTER(WHERE e.department_id IS NOT NULL AND d.department_id IS NULL) AS orphan_department,
 count(d.department_id) AS valid_department,
 count(*) FILTER(WHERE d.department_id IS NOT NULL AND p.provider_id IS NOT NULL AND e.admission_date IS NOT NULL) AS dated_provider_department_facts,
 count(*) FILTER(WHERE d.department_id IS NOT NULL AND p.provider_id IS NOT NULL AND pd.department_id IS NOT NULL) AS comparable_current_department,
 count(*) FILTER(WHERE d.department_id IS NOT NULL AND p.provider_id IS NOT NULL AND pd.department_id IS NOT NULL AND e.department_id<>p.department_id) AS different_current_department
FROM clinical.encounters e
LEFT JOIN clinical.departments d ON e.department_id=d.department_id
LEFT JOIN clinical.providers p ON e.provider_id=p.provider_id
LEFT JOIN clinical.departments pd ON p.department_id=pd.department_id
GROUP BY encounter_month ORDER BY encounter_month
) AS q;

-- DQ08_provider_history_summary: Conflicts prevent inferring exclusive assignment intervals; no provider IDs or individual histories exported.
SELECT json_build_object('check','DQ08_provider_history_summary','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
WITH facts AS (
 SELECT e.provider_id,e.admission_date,e.department_id
 FROM clinical.encounters e JOIN clinical.providers p ON e.provider_id=p.provider_id
 JOIN clinical.departments d ON e.department_id=d.department_id WHERE e.admission_date IS NOT NULL
), provider_counts AS (
 SELECT provider_id,count(*) AS facts,count(DISTINCT department_id) AS departments FROM facts GROUP BY provider_id
), day_counts AS (
 SELECT provider_id,admission_date,count(*) AS facts,count(DISTINCT department_id) AS departments
 FROM facts GROUP BY provider_id,admission_date
), month_counts AS (
 SELECT provider_id,date_trunc('month',admission_date)::date AS month,count(DISTINCT department_id) AS departments
 FROM facts GROUP BY provider_id,month
)
SELECT (SELECT count(*) FROM clinical.providers) AS source_providers,
 (SELECT count(*) FROM facts) AS valid_dated_encounter_facts,
 (SELECT min(admission_date) FROM facts) AS earliest_fact,
 (SELECT max(admission_date) FROM facts) AS latest_fact,
 (SELECT count(*) FROM provider_counts) AS providers_with_facts,
 (SELECT count(*) FROM provider_counts WHERE departments=1) AS providers_one_observed_department,
 (SELECT count(*) FROM provider_counts WHERE departments>1) AS providers_multiple_observed_departments,
 (SELECT count(*) FROM day_counts WHERE departments>1) AS conflicting_provider_days,
 (SELECT sum(facts) FROM day_counts WHERE departments>1) AS facts_on_conflicting_days,
 (SELECT count(DISTINCT provider_id) FROM day_counts WHERE departments>1) AS providers_with_conflicting_days,
 (SELECT count(*) FROM month_counts WHERE departments=1) AS single_department_provider_months,
 (SELECT count(*) FROM month_counts WHERE departments>1) AS multi_department_provider_months
) AS q;

-- DQ08_monthly_history_confidence: Single-department observation is at most moderate confidence for observed event attribution, not proof of employment intervals.
SELECT json_build_object('check','DQ08_monthly_history_confidence','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
WITH facts AS (
 SELECT e.provider_id,date_trunc('month',e.admission_date)::date AS month,e.department_id
 FROM clinical.encounters e JOIN clinical.providers p ON e.provider_id=p.provider_id
 JOIN clinical.departments d ON e.department_id=d.department_id WHERE e.admission_date IS NOT NULL
), pm AS (SELECT provider_id,month,count(*) AS facts,count(DISTINCT department_id) AS departments FROM facts GROUP BY provider_id,month)
SELECT month,count(*) AS provider_months,
 count(*) FILTER(WHERE departments=1) AS single_department_observation_groups,
 count(*) FILTER(WHERE departments>1) AS ambiguous_groups,sum(facts) AS facts
FROM pm GROUP BY month ORDER BY month
) AS q;

-- DQ09_encounter_issue_overlap: Disjoint joint flag combinations; billing aggregated per encounter first. Orphan billing is separate DQ06.
SELECT json_build_object('check','DQ09_encounter_issue_overlap','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
WITH flags AS (
 SELECT e.encounter_id,
 (e.patient_id IS NULL OR p.patient_id IS NULL) AS invalid_patient,
 (e.provider_id IS NULL OR pr.provider_id IS NULL) AS invalid_provider,
 (e.specialty_id IS NULL OR s.specialty_id IS NULL) AS invalid_specialty,
 (e.department_id IS NULL OR d.department_id IS NULL) AS missing_or_invalid_department,
 (e.admission_date IS NULL OR e.discharge_date IS NULL OR e.discharge_date<e.admission_date) AS incomplete_or_reversed_dates
 FROM clinical.encounters e
 LEFT JOIN clinical.patients p ON e.patient_id=p.patient_id
 LEFT JOIN clinical.providers pr ON e.provider_id=pr.provider_id
 LEFT JOIN clinical.specialties s ON e.specialty_id=s.specialty_id
 LEFT JOIN clinical.departments d ON e.department_id=d.department_id
), bills AS (
 SELECT encounter_id,count(*) AS bill_rows,sum(charge_amount) AS charges,sum(paid_amount) AS payments
 FROM clinical.billing GROUP BY encounter_id
)
SELECT invalid_patient,invalid_provider,invalid_specialty,missing_or_invalid_department,incomplete_or_reversed_dates,
 count(*) AS encounters,coalesce(sum(bill_rows),0) AS associated_billing_rows,
 sum(charges) AS associated_charges,sum(payments) AS associated_payments
FROM flags LEFT JOIN bills USING(encounter_id)
GROUP BY invalid_patient,invalid_provider,invalid_specialty,missing_or_invalid_department,incomplete_or_reversed_dates
ORDER BY invalid_patient,invalid_provider,invalid_specialty,missing_or_invalid_department,incomplete_or_reversed_dates
) AS q;

-- DQ09_activity_and_combination_impact: Quantify fan-out separately from distinct encounter/code-pair counts; no changed reporting query or benchmark.
SELECT json_build_object('check','DQ09_activity_and_combination_impact','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
WITH d AS (
 SELECT encounter_id,count(*) AS raw_n,count(DISTINCT icd10_code) AS code_n
 FROM clinical.diagnoses WHERE icd10_code IS NOT NULL GROUP BY encounter_id
), pr AS (
 SELECT encounter_id,count(*) AS raw_n,count(DISTINCT cpt_code) AS code_n
 FROM clinical.procedures WHERE cpt_code IS NOT NULL GROUP BY encounter_id
)
SELECT (SELECT count(*) FROM clinical.encounters) AS source_encounters,
 (SELECT count(*) FROM clinical.encounters e LEFT JOIN clinical.patients p ON e.patient_id=p.patient_id WHERE p.patient_id IS NULL) AS encounters_without_valid_patient,
 (SELECT count(DISTINCT e.patient_id) FROM clinical.encounters e LEFT JOIN clinical.patients p ON e.patient_id=p.patient_id WHERE e.patient_id IS NOT NULL AND p.patient_id IS NULL) AS unmatched_patient_id_values,
 count(*) AS encounters_with_both_code_types,
 sum(d.raw_n*pr.raw_n) AS raw_join_pairs,
 sum(d.code_n*pr.code_n) AS distinct_encounter_code_pair_occurrences
FROM clinical.encounters e JOIN d ON e.encounter_id=d.encounter_id JOIN pr ON e.encounter_id=pr.encounter_id
) AS q;

-- DQ09_specialty_difference_financial_impact: Extend existing disagreement finding to impact; not proof that encounter or current provider specialty is wrong.
SELECT json_build_object('check','DQ09_specialty_difference_financial_impact','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT count(*) AS comparable_encounters,
 count(*) FILTER(WHERE e.specialty_id<>p.specialty_id) AS different_specialties,
 count(DISTINCT e.provider_id) FILTER(WHERE e.specialty_id<>p.specialty_id) AS providers_with_difference,
 sum(b.bill_rows) FILTER(WHERE e.specialty_id<>p.specialty_id) AS billing_rows_for_differences,
 sum(b.charges) FILTER(WHERE e.specialty_id<>p.specialty_id) AS charges_for_differences,
 sum(b.payments) FILTER(WHERE e.specialty_id<>p.specialty_id) AS payments_for_differences
FROM clinical.encounters e JOIN clinical.providers p ON e.provider_id=p.provider_id
LEFT JOIN (SELECT encounter_id,count(*) AS bill_rows,sum(charge_amount) AS charges,sum(paid_amount) AS payments FROM clinical.billing GROUP BY encounter_id) b USING(encounter_id)
WHERE e.specialty_id IS NOT NULL AND p.specialty_id IS NOT NULL
) AS q;

-- DQ10_temporal_overlap: Do not count child-date flags as independent confirmed problems when the parent interval is reversed.
SELECT json_build_object('check','DQ10_temporal_overlap','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT 'diagnoses_after_discharge' AS rule,count(*) AS flagged_rows,
 count(*) FILTER(WHERE e.discharge_date<e.admission_date) AS on_reversed_encounters,
 count(*) FILTER(WHERE e.discharge_date>=e.admission_date) AS on_nonreversed_encounters,
 count(DISTINCT e.encounter_id) AS distinct_encounters
FROM clinical.diagnoses d JOIN clinical.encounters e ON d.encounter_id=e.encounter_id WHERE d.diagnosed_at>e.discharge_date
UNION ALL
SELECT 'procedures_after_discharge',count(*),
 count(*) FILTER(WHERE e.discharge_date<e.admission_date),
 count(*) FILTER(WHERE e.discharge_date>=e.admission_date),count(DISTINCT e.encounter_id)
FROM clinical.procedures d JOIN clinical.encounters e ON d.encounter_id=e.encounter_id WHERE d.performed_at>e.discharge_date
) AS q;

-- DQ10_billing_candidate_amounts: Hypothetical excess assumes one record per group is genuine; not confirmed overbilling or a deletion instruction.
SELECT json_build_object('check','DQ10_billing_candidate_amounts','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
WITH g AS (
 SELECT encounter_id,billed_at,charge_amount,paid_amount,payer_type,count(*) AS n
 FROM clinical.billing
 WHERE encounter_id IS NOT NULL AND billed_at IS NOT NULL AND charge_amount IS NOT NULL
 AND paid_amount IS NOT NULL AND payer_type IS NOT NULL AND payer_type !~ '^[[:space:]]*$'
 GROUP BY encounter_id,billed_at,charge_amount,paid_amount,payer_type HAVING count(*)>1
)
SELECT count(*) AS candidate_groups,sum(n) AS candidate_rows,sum(n-1) AS excess_rows,
 sum(n*charge_amount) AS candidate_row_charges,sum(n*paid_amount) AS candidate_row_payments,
 sum((n-1)*charge_amount) AS hypothetical_excess_charges,sum((n-1)*paid_amount) AS hypothetical_excess_payments
FROM g
) AS q;

-- DQ10_patient_comparison_candidates: Read-only case/edge-whitespace comparison; no sex code mappings or patient linkage asserted.
SELECT json_build_object('check','DQ10_patient_comparison_candidates','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
WITH complete AS (
 SELECT lower(regexp_replace(first_name,'^[[:space:]]+|[[:space:]]+$','','g')) AS first_name,
 lower(regexp_replace(last_name,'^[[:space:]]+|[[:space:]]+$','','g')) AS last_name,
 date_of_birth,lower(sex) AS sex,lower(city) AS city,lower(region) AS region
 FROM clinical.patients
 WHERE first_name IS NOT NULL AND first_name !~ '^[[:space:]]*$'
 AND last_name IS NOT NULL AND last_name !~ '^[[:space:]]*$'
 AND date_of_birth IS NOT NULL AND sex IS NOT NULL AND sex !~ '^[[:space:]]*$'
 AND city IS NOT NULL AND city !~ '^[[:space:]]*$' AND region IS NOT NULL AND region !~ '^[[:space:]]*$'
), g AS (
 SELECT count(*) AS n FROM complete GROUP BY first_name,last_name,date_of_birth,sex,city,region
)
SELECT (SELECT count(*) FROM complete) AS comparable_rows,
 count(*) FILTER(WHERE n>1) AS candidate_groups,
 coalesce(sum(n) FILTER(WHERE n>1),0) AS candidate_rows,
 coalesce(sum(n-1) FILTER(WHERE n>1),0) AS excess_rows
FROM g
) AS q;

-- DQ10_coverage_overlap: Disjoint coverage-gap combinations establish overlap; do not add three absence counts.
SELECT json_build_object('check','DQ10_coverage_overlap','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
WITH d AS (SELECT DISTINCT encounter_id FROM clinical.diagnoses),
 p AS (SELECT DISTINCT encounter_id FROM clinical.procedures),
 b AS (SELECT DISTINCT encounter_id FROM clinical.billing)
SELECT (d.encounter_id IS NULL) AS no_diagnosis,(p.encounter_id IS NULL) AS no_procedure,
 (b.encounter_id IS NULL) AS no_billing,count(*) AS encounters
FROM clinical.encounters e
LEFT JOIN d USING(encounter_id) LEFT JOIN p USING(encounter_id) LEFT JOIN b USING(encounter_id)
GROUP BY no_diagnosis,no_procedure,no_billing ORDER BY no_diagnosis,no_procedure,no_billing
) AS q;

-- DQ10_readmission_context: Context categories retained by original readmission definition; no alternative clinical definition imposed.
SELECT json_build_object('check','DQ10_readmission_context','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
WITH eligible AS (
 SELECT e.* FROM clinical.encounters e JOIN clinical.patients p USING(patient_id)
 WHERE e.admission_date IS NOT NULL AND e.discharge_date IS NOT NULL
 AND e.discharge_date>=e.admission_date
 AND e.discharge_date<=(SELECT max(admission_date)-30 FROM clinical.encounters)
)
SELECT discharge_disposition,count(*) AS eligible_discharges FROM eligible GROUP BY discharge_disposition ORDER BY discharge_disposition
) AS q;


-- DQ99_source_after: Same read-only snapshot digests; client also verifies protected file hashes.
SELECT json_build_object('check','DQ99_source_after','rows',
  COALESCE(json_agg(row_to_json(q)),'[]'::json))
FROM (
SELECT 'specialties' AS table_name,count(*) AS rows,md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY specialty_id)) AS content_digest FROM clinical.specialties t
UNION ALL
SELECT 'departments' AS table_name,count(*) AS rows,md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY department_id)) AS content_digest FROM clinical.departments t
UNION ALL
SELECT 'providers' AS table_name,count(*) AS rows,md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY provider_id)) AS content_digest FROM clinical.providers t
UNION ALL
SELECT 'patients' AS table_name,count(*) AS rows,md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY patient_id)) AS content_digest FROM clinical.patients t
UNION ALL
SELECT 'encounters' AS table_name,count(*) AS rows,md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY encounter_id)) AS content_digest FROM clinical.encounters t
UNION ALL
SELECT 'diagnoses' AS table_name,count(*) AS rows,md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY diagnosis_id)) AS content_digest FROM clinical.diagnoses t
UNION ALL
SELECT 'procedures' AS table_name,count(*) AS rows,md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY procedure_id)) AS content_digest FROM clinical.procedures t
UNION ALL
SELECT 'billing' AS table_name,count(*) AS rows,md5(string_agg(md5(to_jsonb(t)::text),'' ORDER BY billing_id)) AS content_digest FROM clinical.billing t
) AS q;



COMMIT;
