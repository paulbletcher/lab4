-- DE04 Phase 4.7: Add approved constraints and minimal initial join indexes.
-- References: reporting_model.md, reporting_erd.md, dimension_design.md,
-- bridge_design.md, provider_history_design.md, grain_definition.md,
-- refresh_design.md and accepted ADR-001 through ADR-006.
-- Run with PostgreSQL 16 psql connected to an approved reporting database, using -X -f
-- or \i. Run outside an existing transaction; this script manages its own.
-- No data, column definitions, primary keys or publication metadata are changed.
-- REVIEW GAP: provider interval overlap enforcement has no approved mechanism.
-- Per review direction, do not install extensions or add an exclusion constraint,
-- trigger or other mechanism here. Phase 4.7 remains incomplete in this respect.
-- Preserve existing provider nullability: NULL provider_id/valid_from/is_current
-- can bypass some uniqueness/state checks. No new non-null rules are inferred.

\set ON_ERROR_STOP on
\set AUTOCOMMIT on
\pset format aligned
\pset tuples_only off
\pset pager off

-- Verify the database, schema and all 15 core tables plus publication metadata.
DO $guard$
DECLARE
    expected_table text;
BEGIN
    IF current_database() NOT IN ('healthtech_reporting', 'healthtech_reporting_4', 'healthtech_reporting_12') THEN
        RAISE EXCEPTION 'Unexpected database: %. Expected an approved reporting database.',
            current_database();
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM pg_catalog.pg_namespace WHERE nspname = 'reporting'
    ) THEN
        RAISE EXCEPTION 'The reporting schema is missing. Complete Phase 4.1 first.';
    END IF;
    FOREACH expected_table IN ARRAY ARRAY[
        'dim_date', 'dim_specialty', 'dim_patient', 'dim_provider',
        'dim_visit_type', 'dim_diagnosis', 'dim_procedure',
        'fact_encounter', 'fact_billing',
        'bridge_encounter_diagnosis', 'bridge_encounter_procedure',
        'agg_monthly_specialty_activity', 'agg_diagnosis_procedure',
        'agg_specialty_readmission', 'agg_monthly_specialty_revenue',
        'publication_metadata'
    ] LOOP
        IF NOT EXISTS (
            SELECT 1
            FROM pg_catalog.pg_class AS relation
            JOIN pg_catalog.pg_namespace AS namespace
              ON namespace.oid = relation.relnamespace
            WHERE namespace.nspname = 'reporting'
              AND relation.relname = expected_table
              AND relation.relkind IN ('r', 'p')
        ) THEN
            RAISE EXCEPTION 'Required reporting table is missing: reporting.%', expected_table;
        END IF;
    END LOOP;
END;
$guard$;

BEGIN;
-- Keep catalog deparsing deterministic and all target references qualified.
SET LOCAL search_path TO pg_catalog;

-- These specifications live in a psql variable, not a new database table.
-- UNIQUE uses PostgreSQL's default NULLS DISTINCT behavior, allowing unknown
-- members' nullable source values without treating NULL as a confirmed identity.
-- FK MATCH SIMPLE and default NO ACTION preserve nullable unresolved mappings;
-- no cascading actions or new non-null restrictions are added.
SELECT jsonb_agg(to_jsonb(specification)) AS phase47_constraints
FROM (VALUES
    ('dim_date', 'uq_dim_date_full_date', 'u',
     'UNIQUE (full_date)'),
    ('dim_specialty', 'uq_dim_specialty_specialty_id', 'u',
     'UNIQUE (specialty_id)'),
    ('dim_patient', 'uq_dim_patient_patient_id', 'u',
     'UNIQUE (patient_id)'),
    ('dim_visit_type', 'uq_dim_visit_type_visit_type', 'u',
     'UNIQUE (visit_type)'),
    ('dim_diagnosis', 'uq_dim_diagnosis_icd10_code', 'u',
     'UNIQUE (icd10_code)'),
    ('dim_procedure', 'uq_dim_procedure_cpt_code', 'u',
     'UNIQUE (cpt_code)'),
    ('dim_provider', 'uq_dim_provider_provider_id_valid_from', 'u',
     'UNIQUE (provider_id, valid_from)'),
    ('fact_encounter', 'uq_fact_encounter_encounter_id', 'u',
     'UNIQUE (encounter_id)'),
    ('fact_billing', 'uq_fact_billing_billing_id', 'u',
     'UNIQUE (billing_id)'),
    ('dim_provider', 'ck_dim_provider_valid_interval', 'c',
     'CHECK (valid_to IS NULL OR valid_to > valid_from)'),
    ('dim_provider', 'ck_dim_provider_current_status', 'c',
     'CHECK (is_current = (valid_to IS NULL))'),
    ('fact_encounter', 'fk_fact_encounter_patient_key', 'f',
     'FOREIGN KEY (patient_key) REFERENCES reporting.dim_patient(patient_key)'),
    ('fact_encounter', 'fk_fact_encounter_provider_key', 'f',
     'FOREIGN KEY (provider_key) REFERENCES reporting.dim_provider(provider_key)'),
    ('fact_encounter', 'fk_fact_encounter_specialty_key', 'f',
     'FOREIGN KEY (specialty_key) REFERENCES reporting.dim_specialty(specialty_key)'),
    ('fact_encounter', 'fk_fact_encounter_visit_type_key', 'f',
     'FOREIGN KEY (visit_type_key) REFERENCES reporting.dim_visit_type(visit_type_key)'),
    ('fact_encounter', 'fk_fact_encounter_admission_date_key', 'f',
     'FOREIGN KEY (admission_date_key) REFERENCES reporting.dim_date(date_key)'),
    ('fact_encounter', 'fk_fact_encounter_discharge_date_key', 'f',
     'FOREIGN KEY (discharge_date_key) REFERENCES reporting.dim_date(date_key)'),
    ('fact_billing', 'fk_fact_billing_encounter_key', 'f',
     'FOREIGN KEY (encounter_key) REFERENCES reporting.fact_encounter(encounter_key)'),
    ('fact_billing', 'fk_fact_billing_specialty_key', 'f',
     'FOREIGN KEY (specialty_key) REFERENCES reporting.dim_specialty(specialty_key)'),
    ('fact_billing', 'fk_fact_billing_billing_date_key', 'f',
     'FOREIGN KEY (billing_date_key) REFERENCES reporting.dim_date(date_key)'),
    ('bridge_encounter_diagnosis', 'fk_bridge_encounter_diagnosis_encounter_key', 'f',
     'FOREIGN KEY (encounter_key) REFERENCES reporting.fact_encounter(encounter_key)'),
    ('bridge_encounter_diagnosis', 'fk_bridge_encounter_diagnosis_diagnosis_key', 'f',
     'FOREIGN KEY (diagnosis_key) REFERENCES reporting.dim_diagnosis(diagnosis_key)'),
    ('bridge_encounter_procedure', 'fk_bridge_encounter_procedure_encounter_key', 'f',
     'FOREIGN KEY (encounter_key) REFERENCES reporting.fact_encounter(encounter_key)'),
    ('bridge_encounter_procedure', 'fk_bridge_encounter_procedure_procedure_key', 'f',
     'FOREIGN KEY (procedure_key) REFERENCES reporting.dim_procedure(procedure_key)'),
    ('agg_monthly_specialty_activity', 'fk_agg_monthly_specialty_activity_month_key', 'f',
     'FOREIGN KEY (month_key) REFERENCES reporting.dim_date(date_key)'),
    ('agg_monthly_specialty_activity', 'fk_agg_monthly_specialty_activity_specialty_key', 'f',
     'FOREIGN KEY (specialty_key) REFERENCES reporting.dim_specialty(specialty_key)'),
    ('agg_monthly_specialty_activity', 'fk_agg_monthly_specialty_activity_visit_type_key', 'f',
     'FOREIGN KEY (visit_type_key) REFERENCES reporting.dim_visit_type(visit_type_key)'),
    ('agg_diagnosis_procedure', 'fk_agg_diagnosis_procedure_diagnosis_key', 'f',
     'FOREIGN KEY (diagnosis_key) REFERENCES reporting.dim_diagnosis(diagnosis_key)'),
    ('agg_diagnosis_procedure', 'fk_agg_diagnosis_procedure_procedure_key', 'f',
     'FOREIGN KEY (procedure_key) REFERENCES reporting.dim_procedure(procedure_key)'),
    ('agg_specialty_readmission', 'fk_agg_specialty_readmission_specialty_key', 'f',
     'FOREIGN KEY (specialty_key) REFERENCES reporting.dim_specialty(specialty_key)'),
    ('agg_monthly_specialty_revenue', 'fk_agg_monthly_specialty_revenue_month_key', 'f',
     'FOREIGN KEY (month_key) REFERENCES reporting.dim_date(date_key)'),
    ('agg_monthly_specialty_revenue', 'fk_agg_monthly_specialty_revenue_specialty_key', 'f',
     'FOREIGN KEY (specialty_key) REFERENCES reporting.dim_specialty(specialty_key)')
) AS specification(table_name, constraint_name, constraint_type, definition)
\gset

-- Stop on an existing same-name constraint with a different definition or type.
-- Whitespace/parenthesis normalization handles catalog formatting of these
-- simple UNIQUE, FK and row-local CHECK expressions, not arbitrary expressions.
WITH expected AS (
    SELECT * FROM jsonb_to_recordset(:'phase47_constraints'::jsonb)
    AS specification(table_name text, constraint_name text, constraint_type text, definition text)
)
SELECT format('DO $conflict$ BEGIN RAISE EXCEPTION %L; END; $conflict$;',
              'Conflicting or unvalidated constraint: reporting.' || expected.table_name || '.' || expected.constraint_name)
FROM expected
JOIN pg_constraint AS actual
  ON actual.conrelid = to_regclass(format('reporting.%I', expected.table_name))
 AND actual.conname = expected.constraint_name
WHERE actual.contype::text <> expected.constraint_type
   OR NOT actual.convalidated
   OR regexp_replace(pg_get_constraintdef(actual.oid), '[[:space:]()]', '', 'g')
      <> regexp_replace(expected.definition, '[[:space:]()]', '', 'g')
\gexec

-- Check catalogs by owning table and name before adding each constraint.
-- Existing equivalent named constraints are retained. All new constraints are
-- validated immediately; invalid existing data stops the transaction, not repaired.
WITH expected AS (
    SELECT * FROM jsonb_to_recordset(:'phase47_constraints'::jsonb)
    AS specification(table_name text, constraint_name text, constraint_type text, definition text)
)
SELECT format('ALTER TABLE reporting.%I ADD CONSTRAINT %I %s;',
              expected.table_name, expected.constraint_name, expected.definition)
FROM expected
WHERE NOT EXISTS (
    SELECT 1 FROM pg_constraint AS actual
    WHERE actual.conrelid = to_regclass(format('reporting.%I', expected.table_name))
      AND actual.conname = expected.constraint_name
)
ORDER BY expected.constraint_type, expected.table_name, expected.constraint_name
\gexec

-- The approved partial UNIQUE index enforces one current version for a known
-- provider_id. NULL identifiers retain PostgreSQL's default distinct-NULL behavior.
-- Half-open [valid_from, valid_to) lookup semantics permit adjacent versions;
-- the two row-local CHECKs cannot prevent overlaps across provider-version rows.
-- CHECK UNKNOWN is accepted, so nullable starts/state remain an enforcement gap.
-- No unapproved extension, trigger, exclusion constraint or history dates are added.

-- Minimal B-tree indexes for FK columns not already leading a PK/UNIQUE index.
-- Existing composite PKs cover both bridges' encounter_key, activity/revenue
-- month_key, combination diagnosis_key and readmission specialty_key.
-- UNIQUE(provider_id, valid_from) already supports provider-history lookups;
-- date-key indexes below and existing summary PKs support date-based reporting.
SELECT jsonb_agg(to_jsonb(specification)) AS phase47_indexes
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
    ('agg_monthly_specialty_revenue', 'idx_agg_monthly_specialty_revenue_specialty_key', 'specialty_key', false, '')
) AS specification(table_name, index_name, column_name, is_unique, predicate)
\gset

-- As with constraints, do not silently accept a conflicting same-name object.
WITH expected AS (
    SELECT * FROM jsonb_to_recordset(:'phase47_indexes'::jsonb)
    AS specification(table_name text, index_name text, column_name text, is_unique boolean, predicate text)
)
SELECT format('DO $conflict$ BEGIN RAISE EXCEPTION %L; END; $conflict$;',
              'Conflicting or unusable index: reporting.' || expected.index_name)
FROM expected
JOIN pg_namespace AS namespace ON namespace.nspname = 'reporting'
JOIN pg_class AS relation ON relation.relnamespace = namespace.oid AND relation.relname = expected.index_name
LEFT JOIN pg_index AS actual ON actual.indexrelid = relation.oid
WHERE NOT coalesce(actual.indisvalid AND actual.indisready, false)
   OR regexp_replace(CASE WHEN relation.relkind IN ('i', 'I') THEN pg_get_indexdef(relation.oid) END,
                     '[[:space:]()]', '', 'g')
      IS DISTINCT FROM regexp_replace(
          format('CREATE %sINDEX %I ON reporting.%I USING btree (%I)%s',
                 CASE WHEN expected.is_unique THEN 'UNIQUE ' ELSE '' END,
                 expected.index_name, expected.table_name, expected.column_name,
                 CASE WHEN expected.predicate = '' THEN '' ELSE ' WHERE ' || expected.predicate END),
          '[[:space:]()]', '', 'g')
\gexec

WITH expected AS (
    SELECT * FROM jsonb_to_recordset(:'phase47_indexes'::jsonb)
    AS specification(table_name text, index_name text, column_name text, is_unique boolean, predicate text)
)
SELECT format('CREATE %sINDEX IF NOT EXISTS %I ON reporting.%I USING btree (%I)%s;',
              CASE WHEN expected.is_unique THEN 'UNIQUE ' ELSE '' END,
              expected.index_name, expected.table_name, expected.column_name,
              CASE WHEN expected.predicate = '' THEN '' ELSE ' WHERE ' || expected.predicate END)
FROM expected
ORDER BY expected.table_name, expected.index_name
\gexec

\echo 'Verification: active database (approved reporting destination)'
SELECT current_database() AS active_database;

-- One row per expected constraint makes omissions visible as false, not absent rows.
\echo 'Verification: 9 UNIQUE, 21 FK and 2 provider CHECK constraints; found/validated/definition_matches should be t'
WITH expected AS (
    SELECT * FROM jsonb_to_recordset(:'phase47_constraints'::jsonb)
    AS specification(table_name text, constraint_name text, constraint_type text, definition text)
)
SELECT 'reporting.' || expected.table_name AS owning_table,
       expected.constraint_name,
       expected.constraint_type AS kind,
       actual.oid IS NOT NULL AS found,
       coalesce(actual.convalidated, false) AS validated,
       coalesce(actual.contype::text = expected.constraint_type
           AND regexp_replace(pg_get_constraintdef(actual.oid), '[[:space:]()]', '', 'g')
               = regexp_replace(expected.definition, '[[:space:]()]', '', 'g'), false) AS definition_matches,
       pg_get_constraintdef(actual.oid) AS actual_definition
FROM expected
LEFT JOIN pg_constraint AS actual
  ON actual.conrelid = to_regclass(format('reporting.%I', expected.table_name))
 AND actual.conname = expected.constraint_name
ORDER BY expected.constraint_type, expected.table_name, expected.constraint_name;

\echo 'Verification: 16 expected indexes; found/valid/on_expected_table/uniqueness_matches should be t'
WITH expected AS (
    SELECT * FROM jsonb_to_recordset(:'phase47_indexes'::jsonb)
    AS specification(table_name text, index_name text, column_name text, is_unique boolean, predicate text)
)
SELECT 'reporting.' || expected.table_name AS owning_table,
       expected.index_name,
       actual.indexrelid IS NOT NULL AS found,
       coalesce(actual.indisvalid AND actual.indisready, false) AS valid,
       coalesce(actual.indrelid = to_regclass(format('reporting.%I', expected.table_name)), false) AS on_expected_table,
       coalesce(actual.indisunique = expected.is_unique, false) AS uniqueness_matches,
       CASE WHEN relation.relkind IN ('i', 'I') THEN pg_get_indexdef(relation.oid) END AS actual_definition
FROM expected
LEFT JOIN pg_namespace AS namespace ON namespace.nspname = 'reporting'
LEFT JOIN pg_class AS relation ON relation.relnamespace = namespace.oid AND relation.relname = expected.index_name
LEFT JOIN pg_index AS actual ON actual.indexrelid = relation.oid
ORDER BY expected.table_name, expected.index_name;

-- Publication metadata is inspected only; its existing PK/CHECK are unchanged.
\echo 'Verification: existing publication metadata primary key and singleton CHECK'
SELECT 'reporting.publication_metadata' AS owning_table,
       conname AS constraint_name,
       contype AS kind,
       convalidated AS validated,
       pg_get_constraintdef(oid) AS definition
FROM pg_constraint
WHERE conrelid = 'reporting.publication_metadata'::regclass
  AND contype IN ('p', 'c')
ORDER BY conname;

\echo 'UNRESOLVED: provider cross-row overlap enforcement is not implemented; an enforcement mechanism requires review.'
\echo 'LIMIT: provider_id, valid_from and is_current remain nullable; NULLs can bypass uniqueness or CHECK enforcement.'
\echo 'Half-open provider lookups must use valid_from <= observation_time and (valid_to IS NULL or observation_time < valid_to).'

COMMIT;
\unset phase47_constraints
\unset phase47_indexes
