-- DE04 Phase 4.8: Read-only physical validation of the prepared reporting model.
-- References: reporting_model.md, reporting_erd.md, Phase 4.1-4.7 SQL and
-- Phase 9 monitoring DDL (09_create_refresh_run_history.sql, applied first).
-- Use PostgreSQL 16 psql -X -f in a fresh session on an approved reporting database.
-- Do not use --single-transaction. No DDL or data modifications are executed.
-- Generated row-count statements are SELECT only; all specifications are client
-- variables, not temporary tables. Empty reporting tables are permitted.
-- PASS validates the prepared structure, not complete provider-history integrity.

\set ON_ERROR_STOP on
\pset format aligned
\pset tuples_only off
\pset pager off

BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path TO pg_catalog;

SELECT current_database() AS active_database,
       current_setting('transaction_read_only') AS transaction_read_only;
SELECT current_database() IN ('healthtech_reporting', 'healthtech_reporting_4', 'healthtech_reporting_12')
   AND current_setting('transaction_read_only') = 'on'
   AND EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'reporting')
       AS phase48_environment_ok
\gset
\if :phase48_environment_ok
    \echo 'PASS: expected database, reporting schema and read-only transaction.'
\else
    \echo 'FAIL: expected an approved reporting database, an existing reporting schema and a read-only transaction.'
    ROLLBACK;
    -- Deliberate read-only error gives psql a nonzero exit under ON_ERROR_STOP.
    SELECT 1 / 0 AS invalid_validation_environment;
\endif

-- Canonical catalog type names are used, including timestamp with time zone
-- for timestamptz. Original 16 tables retain PK-only non-nullability and no
-- defaults. The additional monitoring table has its explicit NOT NULL/defaults.
SELECT jsonb_agg(to_jsonb(specification)) AS phase48_tables
FROM (VALUES
    ('dim_date', ARRAY['date_key integer', 'full_date date', 'day smallint', 'day_name text',
        'month smallint', 'month_name text', 'quarter smallint', 'year smallint'], ARRAY['date_key']),
    ('dim_specialty', ARRAY['specialty_key integer', 'specialty_id integer', 'specialty_name text'], ARRAY['specialty_key']),
    ('dim_patient', ARRAY['patient_key bigint', 'patient_id integer'], ARRAY['patient_key']),
    ('dim_provider', ARRAY['provider_key bigint', 'provider_id integer', 'full_name text', 'npi text',
        'active boolean', 'hired_at date', 'department_id integer', 'department_name text',
        'hospital_id integer', 'hospital_name text', 'valid_from timestamp with time zone',
        'valid_to timestamp with time zone', 'is_current boolean'], ARRAY['provider_key']),
    ('dim_visit_type', ARRAY['visit_type_key integer', 'visit_type text', 'standardized_label text'], ARRAY['visit_type_key']),
    ('dim_diagnosis', ARRAY['diagnosis_key integer', 'icd10_code text', 'icd10_description text'], ARRAY['diagnosis_key']),
    ('dim_procedure', ARRAY['procedure_key integer', 'cpt_code text', 'cpt_description text'], ARRAY['procedure_key']),
    ('fact_encounter', ARRAY['encounter_key bigint', 'encounter_id integer', 'source_patient_id integer',
        'source_provider_id integer', 'source_specialty_id integer', 'recorded_department_id integer',
        'patient_key bigint', 'provider_key bigint', 'specialty_key integer', 'visit_type_key integer',
        'admission_date_key integer', 'discharge_date_key integer', 'admission_source text',
        'discharge_disposition text', 'readmission_eligible boolean', 'readmitted_within_30_days boolean'], ARRAY['encounter_key']),
    ('fact_billing', ARRAY['billing_key bigint', 'billing_id integer', 'source_encounter_id integer',
        'encounter_key bigint', 'specialty_key integer', 'billing_date_key integer',
        'charge_amount numeric(12,2)', 'paid_amount numeric(12,2)', 'payer_type text', 'payment_status text'], ARRAY['billing_key']),
    ('bridge_encounter_diagnosis', ARRAY['encounter_key bigint', 'diagnosis_key integer'], ARRAY['encounter_key', 'diagnosis_key']),
    ('bridge_encounter_procedure', ARRAY['encounter_key bigint', 'procedure_key integer'], ARRAY['encounter_key', 'procedure_key']),
    ('agg_monthly_specialty_activity', ARRAY['month_key integer', 'specialty_key integer', 'visit_type_key integer',
        'encounter_count bigint', 'distinct_patient_count bigint'], ARRAY['month_key', 'specialty_key', 'visit_type_key']),
    ('agg_diagnosis_procedure', ARRAY['diagnosis_key integer', 'procedure_key integer', 'encounter_count bigint'], ARRAY['diagnosis_key', 'procedure_key']),
    ('agg_specialty_readmission', ARRAY['specialty_key integer', 'eligible_discharge_count bigint', 'readmitted_discharge_count bigint'], ARRAY['specialty_key']),
    ('agg_monthly_specialty_revenue', ARRAY['month_key integer', 'specialty_key integer', 'billing_record_count bigint',
        'total_charges numeric', 'total_paid numeric'], ARRAY['month_key', 'specialty_key']),
    ('publication_metadata', ARRAY['metadata_id smallint', 'last_successful_refresh_at timestamp with time zone',
        'source_snapshot_at timestamp with time zone'], ARRAY['metadata_id']),
    ('refresh_run_history', ARRAY['run_id uuid', 'source_database text', 'destination_database text',
        'started_at timestamp with time zone', 'finished_at timestamp with time zone', 'status text',
        'source_snapshot_at timestamp with time zone', 'records_processed bigint', 'source_row_counts jsonb',
        'duration_ms bigint', 'failure_phase text', 'error_summary text', 'sqlstate character(5)',
        'skip_reason text'], ARRAY['run_id'])
) AS specification(table_name, column_specs, primary_columns)
\gset

-- Independent expected definitions: do not include or execute the DDL scripts.
SELECT jsonb_agg(to_jsonb(specification)) AS phase48_constraints
FROM (VALUES
    ('dim_date', 'uq_dim_date_full_date', 'u', 'UNIQUE (full_date)'),
    ('dim_specialty', 'uq_dim_specialty_specialty_id', 'u', 'UNIQUE (specialty_id)'),
    ('dim_patient', 'uq_dim_patient_patient_id', 'u', 'UNIQUE (patient_id)'),
    ('dim_visit_type', 'uq_dim_visit_type_visit_type', 'u', 'UNIQUE (visit_type)'),
    ('dim_diagnosis', 'uq_dim_diagnosis_icd10_code', 'u', 'UNIQUE (icd10_code)'),
    ('dim_procedure', 'uq_dim_procedure_cpt_code', 'u', 'UNIQUE (cpt_code)'),
    ('dim_provider', 'uq_dim_provider_provider_id_valid_from', 'u', 'UNIQUE (provider_id, valid_from)'),
    ('fact_encounter', 'uq_fact_encounter_encounter_id', 'u', 'UNIQUE (encounter_id)'),
    ('fact_billing', 'uq_fact_billing_billing_id', 'u', 'UNIQUE (billing_id)'),
    ('dim_provider', 'ck_dim_provider_valid_interval', 'c', 'CHECK (valid_to IS NULL OR valid_to > valid_from)'),
    ('dim_provider', 'ck_dim_provider_current_status', 'c', 'CHECK (is_current = (valid_to IS NULL))'),
    ('publication_metadata', 'publication_metadata_metadata_id_check', 'c', 'CHECK (metadata_id = 1)'),
    ('refresh_run_history', 'ck_refresh_history_status', 'c',
        'CHECK (status = ANY (ARRAY[''running''::text, ''succeeded''::text, ''failed''::text, ''skipped''::text, ''outcome_unknown''::text]))'),
    ('refresh_run_history', 'ck_refresh_history_records', 'c', 'CHECK (records_processed >= 0)'),
    ('refresh_run_history', 'ck_refresh_history_counts', 'c', 'CHECK (jsonb_typeof(source_row_counts) = ''object''::text)'),
    ('refresh_run_history', 'ck_refresh_history_duration', 'c', 'CHECK (duration_ms >= 0)'),
    ('refresh_run_history', 'ck_refresh_history_lifecycle', 'c',
        'CHECK ((status = ''running''::text AND finished_at IS NULL AND duration_ms IS NULL) OR (status <> ''running''::text AND finished_at IS NOT NULL AND duration_ms IS NOT NULL))'),
    ('refresh_run_history', 'ck_refresh_history_success', 'c', 'CHECK (status <> ''succeeded''::text OR source_snapshot_at IS NOT NULL)'),
    ('refresh_run_history', 'ck_refresh_history_skip', 'c', 'CHECK (status <> ''skipped''::text OR skip_reason IS NOT NULL)'),
    ('refresh_run_history', 'ck_refresh_history_failure', 'c',
        'CHECK (status <> ALL (ARRAY[''failed''::text, ''outcome_unknown''::text]) OR failure_phase IS NOT NULL)'),
    ('fact_encounter', 'fk_fact_encounter_patient_key', 'f', 'FOREIGN KEY (patient_key) REFERENCES reporting.dim_patient(patient_key)'),
    ('fact_encounter', 'fk_fact_encounter_provider_key', 'f', 'FOREIGN KEY (provider_key) REFERENCES reporting.dim_provider(provider_key)'),
    ('fact_encounter', 'fk_fact_encounter_specialty_key', 'f', 'FOREIGN KEY (specialty_key) REFERENCES reporting.dim_specialty(specialty_key)'),
    ('fact_encounter', 'fk_fact_encounter_visit_type_key', 'f', 'FOREIGN KEY (visit_type_key) REFERENCES reporting.dim_visit_type(visit_type_key)'),
    ('fact_encounter', 'fk_fact_encounter_admission_date_key', 'f', 'FOREIGN KEY (admission_date_key) REFERENCES reporting.dim_date(date_key)'),
    ('fact_encounter', 'fk_fact_encounter_discharge_date_key', 'f', 'FOREIGN KEY (discharge_date_key) REFERENCES reporting.dim_date(date_key)'),
    ('fact_billing', 'fk_fact_billing_encounter_key', 'f', 'FOREIGN KEY (encounter_key) REFERENCES reporting.fact_encounter(encounter_key)'),
    ('fact_billing', 'fk_fact_billing_specialty_key', 'f', 'FOREIGN KEY (specialty_key) REFERENCES reporting.dim_specialty(specialty_key)'),
    ('fact_billing', 'fk_fact_billing_billing_date_key', 'f', 'FOREIGN KEY (billing_date_key) REFERENCES reporting.dim_date(date_key)'),
    ('bridge_encounter_diagnosis', 'fk_bridge_encounter_diagnosis_encounter_key', 'f', 'FOREIGN KEY (encounter_key) REFERENCES reporting.fact_encounter(encounter_key)'),
    ('bridge_encounter_diagnosis', 'fk_bridge_encounter_diagnosis_diagnosis_key', 'f', 'FOREIGN KEY (diagnosis_key) REFERENCES reporting.dim_diagnosis(diagnosis_key)'),
    ('bridge_encounter_procedure', 'fk_bridge_encounter_procedure_encounter_key', 'f', 'FOREIGN KEY (encounter_key) REFERENCES reporting.fact_encounter(encounter_key)'),
    ('bridge_encounter_procedure', 'fk_bridge_encounter_procedure_procedure_key', 'f', 'FOREIGN KEY (procedure_key) REFERENCES reporting.dim_procedure(procedure_key)'),
    ('agg_monthly_specialty_activity', 'fk_agg_monthly_specialty_activity_month_key', 'f', 'FOREIGN KEY (month_key) REFERENCES reporting.dim_date(date_key)'),
    ('agg_monthly_specialty_activity', 'fk_agg_monthly_specialty_activity_specialty_key', 'f', 'FOREIGN KEY (specialty_key) REFERENCES reporting.dim_specialty(specialty_key)'),
    ('agg_monthly_specialty_activity', 'fk_agg_monthly_specialty_activity_visit_type_key', 'f', 'FOREIGN KEY (visit_type_key) REFERENCES reporting.dim_visit_type(visit_type_key)'),
    ('agg_diagnosis_procedure', 'fk_agg_diagnosis_procedure_diagnosis_key', 'f', 'FOREIGN KEY (diagnosis_key) REFERENCES reporting.dim_diagnosis(diagnosis_key)'),
    ('agg_diagnosis_procedure', 'fk_agg_diagnosis_procedure_procedure_key', 'f', 'FOREIGN KEY (procedure_key) REFERENCES reporting.dim_procedure(procedure_key)'),
    ('agg_specialty_readmission', 'fk_agg_specialty_readmission_specialty_key', 'f', 'FOREIGN KEY (specialty_key) REFERENCES reporting.dim_specialty(specialty_key)'),
    ('agg_monthly_specialty_revenue', 'fk_agg_monthly_specialty_revenue_month_key', 'f', 'FOREIGN KEY (month_key) REFERENCES reporting.dim_date(date_key)'),
    ('agg_monthly_specialty_revenue', 'fk_agg_monthly_specialty_revenue_specialty_key', 'f', 'FOREIGN KEY (specialty_key) REFERENCES reporting.dim_specialty(specialty_key)')
) AS specification(table_name, constraint_name, kind, definition)
\gset

SELECT jsonb_agg(to_jsonb(specification)) AS phase48_indexes
FROM (VALUES
    ('dim_provider', 'uq_dim_provider_current', 'provider_id', true, 'is_current'),
    ('fact_encounter', 'idx_fact_encounter_patient_key', 'patient_key', false, ''),
    ('fact_encounter', 'idx_fact_encounter_provider_key', 'provider_key', false, ''),
    ('fact_encounter', 'idx_fact_encounter_specialty_key', 'specialty_key', false, ''),
    ('fact_encounter', 'idx_fact_encounter_visit_type_key', 'visit_type_key', false, ''),
    ('fact_encounter', 'idx_fact_encounter_admission_date_key', 'admission_date_key', false, ''),
    ('fact_encounter', 'idx_fact_encounter_discharge_date_key', 'discharge_date_key', false, ''),
    ('fact_billing', 'idx_fact_billing_encounter_key', 'encounter_key', false, ''),
    ('fact_billing', 'idx_fact_billing_specialty_key', 'specialty_key', false, ''),
    ('fact_billing', 'idx_fact_billing_billing_date_key', 'billing_date_key', false, ''),
    ('bridge_encounter_diagnosis', 'idx_bridge_encounter_diagnosis_diagnosis_key', 'diagnosis_key', false, ''),
    ('bridge_encounter_procedure', 'idx_bridge_encounter_procedure_procedure_key', 'procedure_key', false, ''),
    ('agg_monthly_specialty_activity', 'idx_agg_monthly_specialty_activity_specialty_key', 'specialty_key', false, ''),
    ('agg_monthly_specialty_activity', 'idx_agg_monthly_specialty_activity_visit_type_key', 'visit_type_key', false, ''),
    ('agg_diagnosis_procedure', 'idx_agg_diagnosis_procedure_procedure_key', 'procedure_key', false, ''),
    ('agg_monthly_specialty_revenue', 'idx_agg_monthly_specialty_revenue_specialty_key', 'specialty_key', false, ''),
    ('refresh_run_history', 'idx_refresh_history_started', 'started_at', false, ''),
    ('refresh_run_history', 'idx_refresh_history_snapshot', 'source_snapshot_at', false, 'source_snapshot_at IS NOT NULL'),
    ('refresh_run_history', 'idx_refresh_history_running', 'started_at', false, 'status = ''running''::text')
) AS specification(table_name, index_name, column_name, is_unique, predicate)
\gset

-- Materialize only the report in a client variable. Catalogs are read, not changed.
-- Definition normalization removes formatting whitespace/parentheses for this
-- finite set of simple PK, UNIQUE, FK, CHECK and single-column index definitions.
WITH table_specs AS (
    SELECT * FROM jsonb_to_recordset(:'phase48_tables'::jsonb)
    AS specification(table_name text, column_specs text[], primary_columns text[])
), column_specs AS (
    SELECT specification.table_name, split_part(column_spec, ' ', 1) AS column_name,
           substr(column_spec, strpos(column_spec, ' ') + 1) AS data_type,
           ordinal_position,
           (split_part(column_spec, ' ', 1) = ANY(specification.primary_columns)
            OR (specification.table_name = 'refresh_run_history' AND split_part(column_spec, ' ', 1)
                IN ('source_database', 'destination_database', 'started_at', 'status', 'records_processed', 'source_row_counts'))) AS not_null,
           CASE WHEN specification.table_name = 'refresh_run_history' THEN
               CASE split_part(column_spec, ' ', 1)
                   WHEN 'started_at' THEN 'clock_timestamp()'
                   WHEN 'records_processed' THEN '0'
                   WHEN 'source_row_counts' THEN '''{}''::jsonb'
               END
           END AS default_expression
    FROM table_specs AS specification
    CROSS JOIN LATERAL unnest(specification.column_specs) WITH ORDINALITY AS columns(column_spec, ordinal_position)
), constraint_specs AS (
    SELECT * FROM jsonb_to_recordset(:'phase48_constraints'::jsonb)
    AS specification(table_name text, constraint_name text, kind text, definition text)
    UNION ALL
    SELECT table_name, table_name || '_pkey', 'p',
           'PRIMARY KEY (' || array_to_string(primary_columns, ', ') || ')'
    FROM table_specs
), index_specs AS (
    SELECT specification.*,
           format('CREATE %sINDEX %I ON reporting.%I USING btree (%I%s)%s',
               CASE WHEN is_unique THEN 'UNIQUE ' ELSE '' END,
               index_name, table_name, column_name,
               CASE WHEN index_name = 'idx_refresh_history_started' THEN ' DESC' ELSE '' END,
               CASE WHEN predicate = '' THEN '' ELSE ' WHERE ' || predicate END) AS definition
    FROM jsonb_to_recordset(:'phase48_indexes'::jsonb)
    AS specification(table_name text, index_name text, column_name text, is_unique boolean, predicate text)
), live_tables AS (
    SELECT relation.oid, relation.relname AS table_name, relation.relkind, relation.relpersistence
    FROM pg_class AS relation
    JOIN pg_namespace AS namespace ON namespace.oid = relation.relnamespace
    WHERE namespace.nspname = 'reporting'
), live_columns AS (
    SELECT specification.table_name, attribute.attname AS column_name,
           format_type(attribute.atttypid, attribute.atttypmod) AS data_type,
           attribute.attnum::bigint AS ordinal_position, attribute.attnotnull AS not_null,
           attribute.atthasdef, attribute.attidentity, attribute.attgenerated,
           pg_get_expr(default_value.adbin, default_value.adrelid) AS default_expression
    FROM table_specs AS specification
    JOIN pg_attribute AS attribute
      ON attribute.attrelid = to_regclass(format('reporting.%I', specification.table_name))
    LEFT JOIN pg_attrdef AS default_value
      ON default_value.adrelid = attribute.attrelid AND default_value.adnum = attribute.attnum
    WHERE attribute.attnum > 0 AND NOT attribute.attisdropped
), checks AS (
    SELECT 'TABLE' AS check_group, 'reporting.' || expected.table_name AS object_name,
           CASE WHEN actual.oid IS NULL THEN 'FAIL_MISSING'
                WHEN actual.relkind <> 'r' OR actual.relpersistence <> 'p' THEN 'FAIL_INCORRECT'
                ELSE 'PASS' END AS status,
           'permanent ordinary table' AS expected_definition,
           format('relkind=%s; persistence=%s', actual.relkind, actual.relpersistence) AS actual_definition
    FROM table_specs AS expected
    LEFT JOIN live_tables AS actual ON actual.table_name = expected.table_name
    UNION ALL
    SELECT 'TABLE', 'reporting.' || actual.table_name, 'FAIL_UNEXPECTED',
           'no additional reporting table', 'unexpected table'
    FROM live_tables AS actual
    WHERE actual.relkind IN ('r', 'p')
      AND NOT EXISTS (SELECT 1 FROM table_specs WHERE table_name = actual.table_name)
    UNION ALL
    SELECT 'COLUMN', 'reporting.' || coalesce(expected.table_name, actual.table_name) || '.' || coalesce(expected.column_name, actual.column_name),
           CASE WHEN expected.column_name IS NULL THEN 'FAIL_UNEXPECTED'
                WHEN actual.column_name IS NULL THEN 'FAIL_MISSING'
                WHEN expected.data_type <> actual.data_type OR expected.ordinal_position <> actual.ordinal_position
                  OR expected.not_null <> actual.not_null
                  OR actual.atthasdef <> (expected.default_expression IS NOT NULL)
                  OR regexp_replace(coalesce(actual.default_expression, ''), '[[:space:]()]', '', 'g')
                     <> regexp_replace(coalesce(expected.default_expression, ''), '[[:space:]()]', '', 'g')
                  OR actual.attidentity <> '' OR actual.attgenerated <> '' THEN 'FAIL_INCORRECT'
                ELSE 'PASS' END,
           format('%s; ordinal=%s; not_null=%s; default=%s; no identity/generated',
               expected.data_type, expected.ordinal_position, expected.not_null, coalesce(expected.default_expression, '<none>')),
           format('%s; ordinal=%s; not_null=%s; default=%s; identity=%s; generated=%s',
               actual.data_type, actual.ordinal_position, actual.not_null, coalesce(actual.default_expression, '<none>'), actual.attidentity, actual.attgenerated)
    FROM column_specs AS expected
    FULL JOIN live_columns AS actual USING (table_name, column_name)
    UNION ALL
    SELECT 'CONSTRAINT', 'reporting.' || expected.table_name || '.' || expected.constraint_name,
           CASE WHEN actual.oid IS NULL THEN 'FAIL_MISSING'
                WHEN actual.contype::text <> expected.kind OR NOT actual.convalidated
                  OR actual.condeferrable OR actual.condeferred
                  OR regexp_replace(pg_get_constraintdef(actual.oid), '[[:space:]()]', '', 'g')
                     <> regexp_replace(expected.definition, '[[:space:]()]', '', 'g')
                  OR (expected.kind IN ('p', 'u') AND NOT coalesce(backing.indisvalid AND backing.indisready
                      AND backing.indisunique AND NOT backing.indnullsnotdistinct, false))
                  OR (expected.kind = 'p' AND NOT coalesce(backing.indisprimary, false))
                  OR (expected.kind = 'f' AND (actual.confmatchtype <> 's' OR actual.confupdtype <> 'a' OR actual.confdeltype <> 'a'))
                     THEN 'FAIL_INCORRECT' ELSE 'PASS' END,
           expected.definition,
           format('%s; validated=%s; deferrable=%s; backing_valid=%s',
               pg_get_constraintdef(actual.oid), actual.convalidated, actual.condeferrable, backing.indisvalid)
    FROM constraint_specs AS expected
    LEFT JOIN pg_constraint AS actual
      ON actual.conrelid = to_regclass(format('reporting.%I', expected.table_name))
     AND actual.conname = expected.constraint_name
    LEFT JOIN pg_index AS backing ON backing.indexrelid = actual.conindid
    UNION ALL
    SELECT 'CONSTRAINT', 'reporting.' || specification.table_name || '.' || actual.conname,
           'FAIL_UNEXPECTED', 'only prepared constraints', pg_get_constraintdef(actual.oid)
    FROM table_specs AS specification
    JOIN pg_constraint AS actual ON actual.conrelid = to_regclass(format('reporting.%I', specification.table_name))
    WHERE actual.contype IN ('p', 'u', 'f', 'c', 'x')
      AND NOT EXISTS (
          SELECT 1 FROM constraint_specs
          WHERE table_name = specification.table_name AND constraint_name = actual.conname
      )
    UNION ALL
    SELECT 'INDEX', 'reporting.' || expected.index_name,
           CASE WHEN relation.oid IS NULL THEN 'FAIL_MISSING'
                WHEN actual.indexrelid IS NULL OR NOT actual.indisvalid OR NOT actual.indisready
                  OR actual.indrelid <> to_regclass(format('reporting.%I', expected.table_name))
                  OR actual.indisunique <> expected.is_unique OR actual.indnullsnotdistinct
                  OR regexp_replace(CASE WHEN relation.relkind IN ('i', 'I') THEN pg_get_indexdef(relation.oid) END,
                         '[[:space:]()]', '', 'g')
                     IS DISTINCT FROM regexp_replace(expected.definition, '[[:space:]()]', '', 'g')
                     THEN 'FAIL_INCORRECT' ELSE 'PASS' END,
           expected.definition,
           format('%s; valid=%s; ready=%s', CASE WHEN relation.relkind IN ('i', 'I') THEN pg_get_indexdef(relation.oid) END,
               actual.indisvalid, actual.indisready)
    FROM index_specs AS expected
    LEFT JOIN pg_namespace AS namespace ON namespace.nspname = 'reporting'
    LEFT JOIN pg_class AS relation ON relation.relnamespace = namespace.oid AND relation.relname = expected.index_name
    LEFT JOIN pg_index AS actual ON actual.indexrelid = relation.oid
)
SELECT jsonb_agg(to_jsonb(checks) ORDER BY check_group, object_name) AS phase48_results
FROM checks
\gset

\echo 'Required structure: PASS, FAIL_MISSING, FAIL_INCORRECT or FAIL_UNEXPECTED; expected and actual definitions follow.'
SELECT * FROM jsonb_to_recordset(:'phase48_results'::jsonb)
AS result(check_group text, object_name text, status text, expected_definition text, actual_definition text)
ORDER BY check_group, object_name;

\echo 'Summary: 17 tables, 98 columns, 58 constraints and 19 explicit indexes expected.'
SELECT check_group, status, count(*) AS checks
FROM jsonb_to_recordset(:'phase48_results'::jsonb) AS result(check_group text, status text)
GROUP BY check_group, status
ORDER BY check_group, status;

-- These reviewed limitations are not disguised as successful integrity checks.
\echo 'UNRESOLVED: cross-row provider validity interval overlap enforcement is not implemented.'
\echo 'LIMIT: nullable provider_id, valid_from and is_current can bypass UNIQUE/CHECK enforcement.'
\echo 'SCD validation covers the version PK, provider/start UNIQUE, two CHECKs and partial current-version UNIQUE index only.'
\echo 'Half-open lookup contract: valid_from <= observation_time AND (valid_to IS NULL OR observation_time < valid_to).'
\echo 'No claim of fully enforced provider-history integrity is made, even if all required structure checks PASS.'

-- One SELECT per expected table, combined into a concise exact visible-row report.
-- Missing/non-table objects produce a skipped row; zero rows is not a failure.
\echo 'Reporting row counts visible to the current user; no minimum row count is required.'
WITH expected AS (
    SELECT * FROM jsonb_to_recordset(:'phase48_tables'::jsonb)
    AS specification(table_name text)
)
SELECT string_agg(
    CASE WHEN relation.relkind = 'r' THEN
        format('SELECT %L::text AS table_name, count(*)::bigint AS visible_rows, %L::text AS count_status FROM reporting.%I',
            'reporting.' || expected.table_name, 'COUNTED', expected.table_name)
    ELSE
        format('SELECT %L::text AS table_name, NULL::bigint AS visible_rows, %L::text AS count_status',
            'reporting.' || expected.table_name, 'SKIPPED_MISSING_OR_WRONG_KIND')
    END, ' UNION ALL ' ORDER BY expected.table_name) || ' ORDER BY table_name;'
FROM expected
LEFT JOIN pg_class AS relation ON relation.oid = to_regclass(format('reporting.%I', expected.table_name))
\gexec

SELECT bool_and(status = 'PASS') AS phase48_checks_ok,
       count(*) FILTER (WHERE status <> 'PASS') AS phase48_failure_count
FROM jsonb_to_recordset(:'phase48_results'::jsonb) AS result(status text)
\gset

\if :phase48_checks_ok
    \echo 'PASS: required prepared physical structure matches. Provider-history limitations remain unresolved.'
    COMMIT;
\else
    \echo 'FAIL: required physical structure checks failed:' :phase48_failure_count
    ROLLBACK;
    -- This SELECT deliberately fails without modifying anything. ON_ERROR_STOP
    -- makes psql -f exit unsuccessfully after the detailed report has been shown.
    SELECT 1 / 0 AS required_structure_check_failed;
\endif

\unset phase48_tables
\unset phase48_constraints
\unset phase48_indexes
\unset phase48_results
\unset phase48_environment_ok
\unset phase48_checks_ok
\unset phase48_failure_count
