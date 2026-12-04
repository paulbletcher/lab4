# HealthTech Analytics — Reporting ERD and Table Definitions

**Status:** Original core physical model with Phase 9 monitoring addendum; operational catalog validation executed on 2026-12-04
**Date:** 2026-12-04

## 1. Scope and design authority

**Current deployment addendum:** The original 16-table model below remains intact. Phase 9 adds the independent `refresh_run_history` table described at the end of this document. The extended structural validator has now passed on `healthtech_reporting`: 17 tables, 98 columns, 58 constraints and 19 explicit indexes. [Execution evidence](../../../05_additional_improvement/results/monitoring/08_validate_reporting_structure.sql.txt) supersedes the historical preparation-only execution wording below. The core ERD still describes its original 16 tables; the separate monitoring diagram completes the current deployment.

This document consolidates the reporting ERD and table definitions from the approved [reporting model](reporting_model.md). All tables belong to `healthtech_reporting.reporting`. Uppercase entity labels in the diagram represent the lowercase table names in the definitions below.

The prepared physical model contains 16 tables: seven dimensions, two facts, two bridges, four summaries and `publication_metadata`. The [Phase 4 DDL](../../sql/04_reporting_ddl/) supplies their physical definitions; Phase 4.6 specifies the metadata columns and singleton key without changing the approved atomic-publication requirement. This document describes those scripts, not a verified live database deployment. The [read-only physical validator](../../sql/04_reporting_ddl/08_validate_reporting_structure.sql) has been prepared but not executed.

The approved consolidated model resolves earlier provisional implementation options: unresolved patient and provider relationships use nullable fact keys, and diagnosis/procedure keys use `integer`. Earlier logical documents retain their decision rationale; the consolidated model supplies the implementation specification.

PK = primary key; FK = foreign key; UQ = unique constraint (`UK` in Mermaid). Composite keys apply to the listed columns together. Only primary-key columns are non-nullable in the prepared DDL; all other columns retain nullable definitions and have no defaults or automatic key generators. Diagram cardinalities reflect that physical nullability, including nullable fact date, specialty and visit-type keys. The approved loading rules still require unknown members where specified. Date and specialty are conformed dimensions shared by encounter and billing reporting. Summary relationships reference dimensions, not individual fact rows. The readmission summary has at most one row per specialty, enforced by its primary key.

## 2. Consolidated reporting ERD

```mermaid
erDiagram
    DIM_DATE {
        integer date_key PK
        date full_date UK
        smallint day
        text day_name
        smallint month
        text month_name
        smallint quarter
        smallint year
    }
    DIM_SPECIALTY {
        integer specialty_key PK
        integer specialty_id UK
        text specialty_name
    }
    DIM_PATIENT {
        bigint patient_key PK
        integer patient_id UK
    }
    DIM_PROVIDER {
        bigint provider_key PK
        integer provider_id "UQ together with valid_from"
        text full_name
        text npi
        boolean active
        date hired_at
        integer department_id
        text department_name
        integer hospital_id
        text hospital_name
        timestamptz valid_from "UQ together with provider_id"
        timestamptz valid_to "NULL for a current version"
        boolean is_current
    }
    DIM_VISIT_TYPE {
        integer visit_type_key PK
        text visit_type UK
        text standardized_label
    }
    DIM_DIAGNOSIS {
        integer diagnosis_key PK
        text icd10_code UK
        text icd10_description
    }
    DIM_PROCEDURE {
        integer procedure_key PK
        text cpt_code UK
        text cpt_description
    }
    FACT_ENCOUNTER {
        bigint encounter_key PK
        integer encounter_id UK
        integer source_patient_id
        integer source_provider_id
        integer source_specialty_id
        integer recorded_department_id
        bigint patient_key FK
        bigint provider_key FK
        integer specialty_key FK
        integer visit_type_key FK
        integer admission_date_key FK
        integer discharge_date_key FK
        text admission_source
        text discharge_disposition
        boolean readmission_eligible
        boolean readmitted_within_30_days
    }
    FACT_BILLING {
        bigint billing_key PK
        integer billing_id UK
        integer source_encounter_id
        bigint encounter_key FK
        integer specialty_key FK
        integer billing_date_key FK
        numeric charge_amount "numeric(12,2)"
        numeric paid_amount "numeric(12,2)"
        text payer_type
        text payment_status
    }
    BRIDGE_ENCOUNTER_DIAGNOSIS {
        bigint encounter_key PK,FK
        integer diagnosis_key PK,FK
    }
    BRIDGE_ENCOUNTER_PROCEDURE {
        bigint encounter_key PK,FK
        integer procedure_key PK,FK
    }
    AGG_MONTHLY_SPECIALTY_ACTIVITY {
        integer month_key PK,FK
        integer specialty_key PK,FK
        integer visit_type_key PK,FK
        bigint encounter_count
        bigint distinct_patient_count
    }
    AGG_DIAGNOSIS_PROCEDURE {
        integer diagnosis_key PK,FK
        integer procedure_key PK,FK
        bigint encounter_count
    }
    AGG_SPECIALTY_READMISSION {
        integer specialty_key PK,FK
        bigint eligible_discharge_count
        bigint readmitted_discharge_count
    }
    AGG_MONTHLY_SPECIALTY_REVENUE {
        integer month_key PK,FK
        integer specialty_key PK,FK
        bigint billing_record_count
        numeric total_charges
        numeric total_paid
    }
    PUBLICATION_METADATA {
        smallint metadata_id PK "CHECK metadata_id = 1"
        timestamptz last_successful_refresh_at "nullable; no default"
        timestamptz source_snapshot_at "nullable; no default"
    }

    DIM_DATE |o--o{ FACT_ENCOUNTER : admission_date
    DIM_DATE |o--o{ FACT_ENCOUNTER : discharge_date
    DIM_DATE |o--o{ FACT_BILLING : billing_date

    DIM_SPECIALTY |o--o{ FACT_ENCOUNTER : specialty
    DIM_SPECIALTY |o--o{ FACT_BILLING : specialty

    DIM_PATIENT |o--o{ FACT_ENCOUNTER : patient
    DIM_PROVIDER |o--o{ FACT_ENCOUNTER : provider_version
    DIM_VISIT_TYPE |o--o{ FACT_ENCOUNTER : visit_type

    FACT_ENCOUNTER |o--o{ FACT_BILLING : billing_records

    FACT_ENCOUNTER ||--o{ BRIDGE_ENCOUNTER_DIAGNOSIS : diagnoses
    DIM_DIAGNOSIS ||--o{ BRIDGE_ENCOUNTER_DIAGNOSIS : code

    FACT_ENCOUNTER ||--o{ BRIDGE_ENCOUNTER_PROCEDURE : procedures
    DIM_PROCEDURE ||--o{ BRIDGE_ENCOUNTER_PROCEDURE : code

    DIM_DATE ||--o{ AGG_MONTHLY_SPECIALTY_ACTIVITY : month
    DIM_SPECIALTY ||--o{ AGG_MONTHLY_SPECIALTY_ACTIVITY : specialty
    DIM_VISIT_TYPE ||--o{ AGG_MONTHLY_SPECIALTY_ACTIVITY : visit_type

    DIM_DIAGNOSIS ||--o{ AGG_DIAGNOSIS_PROCEDURE : diagnosis
    DIM_PROCEDURE ||--o{ AGG_DIAGNOSIS_PROCEDURE : procedure

    DIM_SPECIALTY ||--o| AGG_SPECIALTY_READMISSION : specialty

    DIM_DATE ||--o{ AGG_MONTHLY_SPECIALTY_REVENUE : month
    DIM_SPECIALTY ||--o{ AGG_MONTHLY_SPECIALTY_REVENUE : specialty
```

The summary tables are derived from the detailed reporting model during refresh. Their derivation is not represented as a direct foreign key to individual fact records. `PUBLICATION_METADATA` has no foreign-key relationship; its connection to reporting publication is transactional, not relational. All 21 prepared foreign keys use nullable-compatible MATCH SIMPLE and NO ACTION rather than cascading actions.


## 3. Dimension Tables

The following column definitions reflect the prepared physical DDL and approved consolidated model. Non-key columns remain nullable, including provider identifiers and validity/state fields; this limits some provider-integrity enforcement as detailed below.

PK = Primary key.
FK = Foreign key.
UQ = Unique constraint.

### dim_date

**Grain:** One row per calendar date, plus an unknown member.

| Column     | Proposed data type | Role |
| ---------- | ------------------ | ---- |
| date_key   | integer            | PK   |
| full_date  | date               | UQ   |
| day        | smallint           |      |
| day_name   | text               |      |
| month      | smallint           |      |
| month_name | text               |      |
| quarter    | smallint           |      |
| year       | smallint           |      |

Use YYYYMMDD integer keys for actual calendar dates and reserve key 0 for an unknown date. The unknown member has no actual calendar date.

Reuse the dimension for admission, discharge and billing dates.

### dim_specialty

**Grain:** One row per source specialty, plus an unknown member.

| Column         | Proposed data type | Role |
| -------------- | ------------------ | ---- |
| specialty_key  | integer            | PK   |
| specialty_id   | integer            | UQ   |
| specialty_name | text               |      |

Reserve key 0 for missing or unmatched specialties.

### dim_patient

**Grain:** One row per source patient.

| Column      | Proposed data type | Role |
| ----------- | ------------------ | ---- |
| patient_key | bigint             | PK   |
| patient_id  | integer            | UQ   |

Only identifiers required for patient-level reporting are retained.

Missing or unmatched patients will have NULL patient keys in the encounter fact. Their original source identifiers remain traceable.

### dim_provider

**Grain:** One row per observed provider department assignment version.

| Column          | Proposed data type | Role              |
| --------------- | ------------------ | ----------------- |
| provider_key    | bigint             | PK                |
| provider_id     | integer            | Source identifier |
| full_name       | text               |                   |
| npi             | text               |                   |
| active          | boolean            |                   |
| hired_at        | date               |                   |
| department_id   | integer            |                   |
| department_name | text               |                   |
| hospital_id     | integer            |                   |
| hospital_name   | text               |                   |
| valid_from      | timestamptz        |                   |
| valid_to        | timestamptz        | Nullable          |
| is_current      | boolean            |                   |

Approved integrity requirements and prepared enforcement:

- `uq_dim_provider_provider_id_valid_from`: UNIQUE (`provider_id`, `valid_from`), with PostgreSQL's default NULLS DISTINCT behavior.
- `uq_dim_provider_current`: partial unique B-tree index on `provider_id` WHERE `is_current`, enforcing at most one current version for each non-NULL source provider identifier.
- `ck_dim_provider_valid_interval`: CHECK (`valid_to IS NULL OR valid_to > valid_from`).
- `ck_dim_provider_current_status`: CHECK (`is_current = (valid_to IS NULL)`).
- **Unresolved:** cross-row interval overlap prevention has no approved enforcement mechanism and is not implemented. No extension, exclusion constraint or trigger was introduced.

Provider validity uses half-open intervals: `valid_from <= observation_time AND (valid_to IS NULL OR observation_time < valid_to)`. Adjacent versions can meet at the same timestamp without overlapping. The row-local CHECK constraints do not enforce this cross-row rule.

As explicitly retained during Phase 4.7 review, `provider_id`, `valid_from` and `is_current` remain nullable. UNIQUE permits multiple NULL keys, and CHECK expressions evaluating to UNKNOWN are accepted. Missing starts or state indicators can therefore bypass parts of the interval/state checks. **Provider-history integrity is not fully enforced**, even when every prepared structural check passes. Historical versions must still be preserved and observation times must not be invented.

Version timestamps represent when assignments were observed, not independently verified employment effective dates.

Department and hospital attributes are deliberately denormalized.

Historical encounter departments will remain separate from provider assignment history.

### dim_visit_type

**Grain:** One row per recorded visit category, plus an unknown member.

| Column             | Proposed data type | Role |
| ------------------ | ------------------ | ---- |
| visit_type_key     | integer            | PK   |
| visit_type         | text               | UQ   |
| standardized_label | text               |      |

Known categories are outpatient, inpatient and emergency.

Missing categories use the unknown member. Unexpected categories must remain distinguishable.

### dim_diagnosis

**Grain:** One row per distinct usable recorded diagnosis code.

| Column            | Proposed data type | Role |
| ----------------- | ------------------ | ---- |
| diagnosis_key     | integer            | PK   |
| icd10_code        | text               | UQ   |
| icd10_description | text               |      |

Original codes are preserved. Unverified punctuation variants must not be merged.

Where a code has conflicting descriptions, flag the conflict and avoid selecting an unsupported authoritative label.

### dim_procedure

**Grain:** One row per distinct usable recorded procedure code.

| Column          | Proposed data type | Role |
| --------------- | ------------------ | ---- |
| procedure_key   | integer            | PK   |
| cpt_code        | text               | UQ   |
| cpt_description | text               |      |

Original procedure codes are preserved. Conflicting descriptions must be handled consistently with the diagnosis dimension.

## 4. Fact Tables

### fact_encounter

**Grain:** One row per unique source encounter.

| Column                    | Proposed data type | Role                        |
| ------------------------- | ------------------ | --------------------------- |
| encounter_key             | bigint             | PK                          |
| encounter_id              | integer            | UQ                          |
| source_patient_id         | integer            | Source traceability         |
| source_provider_id        | integer            | Source traceability         |
| source_specialty_id       | integer            | Source traceability         |
| recorded_department_id    | integer            | Historical event evidence   |
| patient_key               | bigint             | Nullable FK to dim_patient  |
| provider_key              | bigint             | Nullable FK to dim_provider |
| specialty_key             | integer            | FK to dim_specialty         |
| visit_type_key            | integer            | FK to dim_visit_type        |
| admission_date_key        | integer            | FK to dim_date              |
| discharge_date_key        | integer            | FK to dim_date              |
| admission_source          | text               |                             |
| discharge_disposition     | text               |                             |
| readmission_eligible      | boolean            | Derived measure             |
| readmitted_within_30_days | boolean            | Nullable derived measure    |

All source encounters must remain represented.

An unresolved patient or provider relationship must not cause an encounter to be dropped.

Provider versions may be assigned only where observed history supports the association. Unsupported historical assignments remain NULL.

Date arithmetic must use actual calendar dates, not arithmetic on YYYYMMDD keys.

Readmission outcomes must be NULL for ineligible encounters, false for eligible encounters without qualifying returns, and true for eligible encounters with qualifying returns.

### fact_billing

**Grain:** One row per unique source billing record.

| Column              | Proposed data type | Role                          |
| ------------------- | ------------------ | ----------------------------- |
| billing_key         | bigint             | PK                            |
| billing_id          | integer            | UQ                            |
| source_encounter_id | integer            | Source traceability           |
| encounter_key       | bigint             | Nullable FK to fact_encounter |
| specialty_key       | integer            | FK to dim_specialty           |
| billing_date_key    | integer            | FK to dim_date                |
| charge_amount       | numeric(12,2)      | Measure                       |
| paid_amount         | numeric(12,2)      | Measure                       |
| payer_type          | text               |                               |
| payment_status      | text               |                               |

All source billing records must remain represented, including orphaned records.

Specialty attribution is derived from the associated encounter, not the provider's current specialty.

Financial amounts must remain unchanged unless supported by an explicitly documented transformation rule.

## 5. Bridge Tables

### bridge_encounter_diagnosis

**Grain:** One row per distinct encounter-diagnosis code association.

| Column        | Data type | Role             |
| ------------- | --------- | ---------------- |
| encounter_key | bigint    | PK component, FK |
| diagnosis_key | integer   | PK component, FK |

Composite primary key: (encounter_key, diagnosis_key).

### bridge_encounter_procedure

**Grain:** One row per distinct encounter-procedure code association.

| Column        | Data type | Role             |
| ------------- | --------- | ---------------- |
| encounter_key | bigint    | PK component, FK |
| procedure_key | integer   | PK component, FK |

Composite primary key: (encounter_key, procedure_key).

Both bridges must exclude missing codes and unmatched encounter references while preserving data-quality evidence.

Neither bridge contains financial measurements.

## 6. Pre-computed Reporting Tables

### agg_monthly_specialty_activity

**Grain:** One row per admission month, specialty and visit type.

| Column                 | PostgreSQL type | Role             |
| ---------------------- | --------------- | ---------------- |
| month_key              | integer         | PK component, FK |
| specialty_key          | integer         | PK component, FK |
| visit_type_key         | integer         | PK component, FK |
| encounter_count        | bigint          | Measure          |
| distinct_patient_count | bigint          | Measure          |

Composite primary key: (month_key, specialty_key, visit_type_key).

### agg_diagnosis_procedure

**Grain:** One row per distinct diagnosis-procedure code pair.

| Column          | PostgreSQL type | Role             |
| --------------- | --------------- | ---------------- |
| diagnosis_key   | integer         | PK component, FK |
| procedure_key   | integer         | PK component, FK |
| encounter_count | bigint          | Measure          |

Composite primary key: (diagnosis_key, procedure_key).

### agg_specialty_readmission

**Grain:** One row per original discharge specialty.

| Column                     | PostgreSQL type | Role    |
| -------------------------- | --------------- | ------- |
| specialty_key              | integer         | PK, FK  |
| eligible_discharge_count   | bigint          | Measure |
| readmitted_discharge_count | bigint          | Measure |

Primary key: specialty_key.

Calculate readmission percentages from the stored numerator and denominator. A zero denominator produces an undefined rate, not zero percent.

### agg_monthly_specialty_revenue

**Grain:** One row per billing month and specialty.

| Column               | PostgreSQL type | Role             |
| -------------------- | --------------- | ---------------- |
| month_key            | integer         | PK component, FK |
| specialty_key        | integer         | PK component, FK |
| billing_record_count | bigint          | Measure          |
| total_charges        | numeric         | Measure          |
| total_paid           | numeric         | Measure          |

Composite primary key: (month_key, specialty_key).

Use bigint for aggregate counts and numeric for financial totals.

Summary keys must reference their corresponding dimensions.

Month keys will reference the first calendar day of each reporting month in dim_date. Missing billing or admission dates will use the unknown date member.

Missing financial amounts must not be converted to zero. Missing-amount counts must remain available through quality validation.

## 7. Supporting Publication Metadata

### publication_metadata

**Grain:** At most one row describing the last successful reporting publication.

| Column                     | PostgreSQL type | Role                         |
| -------------------------- | --------------- | ---------------------------- |
| metadata_id                | smallint        | PK; CHECK (`metadata_id = 1`) |
| last_successful_refresh_at | timestamptz     | Nullable publication time    |
| source_snapshot_at         | timestamptz     | Nullable source snapshot time |

The primary key and singleton CHECK permit only identifier 1. Neither timestamp has an automatic default, and no initial row is inserted by the DDL. Phase 5 will insert the first record during the first successful refresh, then update both timestamps within the same transaction that publishes reporting data. A rollback must preserve the previous data and metadata together.

This is not a refresh execution log. Detailed refresh execution monitoring and stale-data detection remain Phase 9 work. No metadata foreign keys or additional columns are introduced.


## 8. Business rules and implementation boundary

- [Business requirements, Sections 6.1–6.5](business_requirements.md#6-status-of-business-rules) define the adopted project assumptions, including encounter-level specialty attribution, matched patient identity, 30-day readmissions, separate charges and payments, and distinct encounter-code combinations. These assumptions are not verified client policies.
- [Fact-table grains](grain_definition.md) and [bridge design](bridge_design.md) protect encounter and billing measures from join fan-out. Each distinct diagnosis-procedure pair contributes once per encounter; co-occurrence does not establish treatment causality.
- [Provider history design](provider_history_design.md) defines observed SCD Type 2 assignments, half-open timestamp intervals, ambiguity handling and preservation of historical fact associations. Recorded encounter departments remain separate; unsupported history remains unknown.
- [Refresh design](refresh_design.md) defines daily 02:00 UTC refreshes, consistent read-only extraction, stable surrogate keys, a shared non-blocking transaction-level advisory lock, atomic publication and rollback. The schedule is an engineering assumption. Failed and skipped execution records persist outside a rolled-back publication transaction.
- Distinct patient counts cannot be summed across groups. Readmission rates use combined numerators and denominators rather than averages of percentages. Missing financial amounts remain unknown; financial totals must not be multiplied through bridges.

Phase 4.8 preparation documents the physical definitions in SQL files 01-07 and supplies a read-only validation script. Those scripts were not executed as part of this preparation, so live database conformance and row counts are not claimed. Accepted ADRs, grains and business rules are unchanged. Performance and refresh behavior remain to be demonstrated at both required dataset scales.

## 9. Physical constraints, indexes and validation

- The prepared model has 16 primary keys, nine natural/source/version UNIQUE constraints, 21 foreign keys, two provider CHECK constraints and the metadata singleton CHECK. UNIQUE constraints retain NULLS DISTINCT behavior; nullable unmatched fact relationships are preserved.
- There are 16 explicit initial indexes: 15 B-tree indexes on FK columns not already leading a primary/unique index, plus the partial unique provider-current index. Primary and UNIQUE constraints provide their own backing indexes. The provider/version-start UNIQUE already supports provider-history lookups; summary primary keys support month filters.
- The validator checks all 16 tables and 84 ordered columns, canonical PostgreSQL types, PK-only non-nullability, absent defaults/generators, all 49 named constraints and their definitions/validation state, and all 16 explicit index definitions and validity. It distinguishes missing, incorrect and unexpected table/column/constraint definitions, reports visible row counts without requiring loaded data, and exits unsuccessfully on a required failure.
- A successful structural validation does not resolve provider interval overlaps or nullable provider-state gaps. It also does not validate ETL behavior, unknown-member loading, month-key semantics, readmission calculations, source reconciliation or reporting performance. These remain separate implementation/validation responsibilities.


## 10. Phase 9 monitoring table (independent of publication)

```mermaid
erDiagram
    REFRESH_RUN_HISTORY {
        uuid run_id PK
        text source_database
        text destination_database
        timestamptz started_at
        timestamptz finished_at
        text status
        timestamptz source_snapshot_at
        bigint records_processed
        jsonb source_row_counts
        bigint duration_ms
        text failure_phase
        text error_summary
        char sqlstate
        text skip_reason
    }
```

One row is one refresh invocation. `sqlstate` has physical type `character(5)`. Source/destination, start time, status, records processed and source counts are NOT NULL; all other non-key fields are nullable. Defaults are database clock time, zero records and an empty JSON object. Eight named CHECKs constrain status, metrics and lifecycle; three explicit indexes support recent starts, snapshot matching and old running attempts. There is no foreign key to publication metadata: independent failure/skip history must survive publication rollback. [09_create_refresh_run_history.sql](../../sql/04_reporting_ddl/09_create_refresh_run_history.sql) is the authoritative definition.
