# HealthTech Analytics — Reporting ERD and Table Definitions

**Status:** Consolidated — Phase 3.8 final design review
**Date:** 2026-12-03

## 1. Scope and design authority

This document consolidates the reporting ERD and table definitions from the approved [reporting model](reporting_model.md). All tables belong to `healthtech_reporting.reporting`. Uppercase entity labels in the diagram represent the lowercase table names in the definitions below.

The model contains seven dimensions, two facts, two bridges and four summaries. Supporting publication metadata is specified separately; its physical table name, columns and key are not prescribed by the approved model and must be defined during Phase 4 without changing its atomic-publication requirement.

The approved consolidated model resolves earlier provisional implementation options: unresolved patient and provider relationships use nullable fact keys, and diagnosis/procedure keys use `integer`. Earlier logical documents retain their decision rationale; the consolidated model supplies the implementation specification.

PK = primary key; FK = foreign key; UQ = unique constraint. Optional parent relationships in the diagram correspond to nullable foreign keys. Required dimension relationships use unknown members where specified. Summary relationships are dimension references, not direct links to individual fact rows. The readmission summary has at most one row per specialty, enforced by its primary key.

## 2. Consolidated reporting ERD

```mermaid
erDiagram
    DIM_DATE ||--o{ FACT_ENCOUNTER : admission_date
    DIM_DATE ||--o{ FACT_ENCOUNTER : discharge_date
    DIM_DATE ||--o{ FACT_BILLING : billing_date

    DIM_SPECIALTY ||--o{ FACT_ENCOUNTER : specialty
    DIM_SPECIALTY ||--o{ FACT_BILLING : specialty

    DIM_PATIENT |o--o{ FACT_ENCOUNTER : patient
    DIM_PROVIDER |o--o{ FACT_ENCOUNTER : provider_version
    DIM_VISIT_TYPE ||--o{ FACT_ENCOUNTER : visit_type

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

    DIM_SPECIALTY ||--o{ AGG_SPECIALTY_READMISSION : specialty

    DIM_DATE ||--o{ AGG_MONTHLY_SPECIALTY_REVENUE : month
    DIM_SPECIALTY ||--o{ AGG_MONTHLY_SPECIALTY_REVENUE : specialty
```

The summary tables are derived from the detailed reporting model during refresh. Their derivation is not represented as a direct foreign key to individual fact records.


## 3. Dimension Tables

The following column definitions form the proposed physical implementation specification.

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

Required constraints:

- Unique combination of provider_id and valid_from.
- At most one current version per provider.
- Non-overlapping validity intervals.
- Current versions have NULL valid_to.
- Historical versions have valid_to greater than valid_from.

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

Columns:

- month_key
- specialty_key
- visit_type_key
- encounter_count
- distinct_patient_count

Composite primary key: (month_key, specialty_key, visit_type_key).

### agg_diagnosis_procedure

**Grain:** One row per distinct diagnosis-procedure code pair.

Columns:

- diagnosis_key
- procedure_key
- encounter_count

Composite primary key: (diagnosis_key, procedure_key).

### agg_specialty_readmission

**Grain:** One row per original discharge specialty.

Columns:

- specialty_key
- eligible_discharge_count
- readmitted_discharge_count

Primary key: specialty_key.

Calculate readmission percentages from the stored numerator and denominator. A zero denominator produces an undefined rate, not zero percent.

### agg_monthly_specialty_revenue

**Grain:** One row per billing month and specialty.

Columns:

- month_key
- specialty_key
- billing_record_count
- total_charges
- total_paid

Composite primary key: (month_key, specialty_key).

Use bigint for aggregate counts and numeric for financial totals.

Summary keys must reference their corresponding dimensions.

Month keys will reference the first calendar day of each reporting month in dim_date. Missing billing or admission dates will use the unknown date member.

Missing financial amounts must not be converted to zero. Missing-amount counts must remain available through quality validation.

## 7. Supporting Publication Metadata

Maintain a small reporting publication-metadata table containing the last successful refresh timestamp and source snapshot timestamp.

Update this information atomically with the reporting data.

Detailed refresh execution monitoring and stale-data detection will be implemented as the project's additional improvement.


## 8. Business rules and implementation boundary

- [Business requirements, Sections 6.1–6.5](business_requirements.md#6-status-of-business-rules) define the adopted project assumptions, including encounter-level specialty attribution, matched patient identity, 30-day readmissions, separate charges and payments, and distinct encounter-code combinations. These assumptions are not verified client policies.
- [Fact-table grains](grain_definition.md) and [bridge design](bridge_design.md) protect encounter and billing measures from join fan-out. Each distinct diagnosis-procedure pair contributes once per encounter; co-occurrence does not establish treatment causality.
- [Provider history design](provider_history_design.md) defines observed SCD Type 2 assignments, half-open timestamp intervals, ambiguity handling and preservation of historical fact associations. Recorded encounter departments remain separate; unsupported history remains unknown.
- [Refresh design](refresh_design.md) defines daily 02:00 UTC refreshes, consistent read-only extraction, stable surrogate keys, a shared non-blocking transaction-level advisory lock, atomic publication and rollback. The schedule is an engineering assumption. Failed and skipped execution records persist outside a rolled-back publication transaction.
- Distinct patient counts cannot be summed across groups. Readmission rates use combined numerators and denominators rather than averages of percentages. Missing financial amounts remain unknown; financial totals must not be multiplied through bridges.

Phase 3 defines the design only. Physical constraints, indexes, publication metadata details and implementation validation belong to subsequent phases. No DDL or database changes are part of this consolidation. Performance and refresh behavior remain to be demonstrated at both required dataset scales.
