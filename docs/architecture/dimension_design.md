# HealthTech Analytics — Dimension Design

**Status:** Accepted — Phase 3.4  
**Date:** 2026-12-03

## 1. Purpose

This document defines the dimensions supporting the HealthTech reporting model.

The design follows the fact-table grains established in `grain_definition.md` and the business rules documented in `business_requirements.md`.

The reporting model will use seven dimension tables, two fact tables and separate diagnosis and procedure bridge structures.

## 2. Dimension Definitions

### 2.1 Date Dimension — `dim_date`

**Grain:** One row per calendar date, plus an unknown member.

**Proposed attributes:**

| Attribute  | Purpose              |
| ---------- | -------------------- |
| date_key   | Dimension key        |
| full_date  | Actual calendar date |
| day        | Day of the month     |
| day_name   | Name of the weekday  |
| month      | Month number         |
| month_name | Name of the month    |
| quarter    | Calendar quarter     |
| year       | Calendar year        |

**Design justification**

The date dimension centralizes calendar information and supports consistent monthly reporting.

It will be shared between the encounter and billing fact tables.

The dimension will serve multiple date roles, including admission date, discharge date and billing date.

Missing discharge dates must remain distinguishable from actual calendar dates.

### 2.2 Specialty Dimension — `dim_specialty`

**Grain:** One row per source specialty, plus an unknown member.

**Source:** `clinical.specialties`

| Attribute      | Purpose                    |
| -------------- | -------------------------- |
| specialty_key  | Surrogate key              |
| specialty_id   | Original source identifier |
| specialty_name | Descriptive specialty name |

**Design justification**

The specialty dimension supports monthly encounter activity, readmission reporting and financial reporting.

It is a conformed dimension shared between `fact_encounter` and `fact_billing`.

Specialty attribution will follow the encounter-level specialty rule established in Section 6.1 of `business_requirements.md`.

An unknown specialty member will accommodate missing or unmatched specialty references without dropping fact records.

### 2.3 Patient Dimension — `dim_patient`

**Grain:** One row per patient record in the source patient table.

**Source:** `clinical.patients`

| Attribute   | Purpose                            |
| ----------- | ---------------------------------- |
| patient_key | Surrogate key                      |
| patient_id  | Original source patient identifier |

**Design justification**

The patient dimension supports distinct patient counting and patient-level readmission calculations.

Patient names, dates of birth, sex and residential information are not required for the four requested reports and will not be copied into this dimension.

Only identifiers matching existing source patient records will qualify for distinct patient and readmission calculations.

The approved [consolidated reporting model](reporting_model.md) selects nullable `fact_encounter.patient_key` values for missing or unmatched patients. No artificial patient member is used for distinct patient or readmission calculations.

The original unmatched references must remain traceable for data-quality investigation.

A matching patient identifier establishes a valid source relationship, not independently verified real-world identity.

### 2.4 Provider Dimension — `dim_provider`

**Grain:** One row per recorded version of a provider's assignment information.

**Sources:**

- `clinical.providers`
- `clinical.departments`

| Attribute       | Purpose                                      |
| --------------- | -------------------------------------------- |
| provider_key    | Surrogate key identifying a provider version |
| provider_id     | Original provider identifier                 |
| full_name       | Provider name                                |
| npi             | Recorded provider identifier                 |
| active          | Recorded active status                       |
| hired_at        | Recorded hiring date                         |
| department_id   | Department identifier                        |
| department_name | Department name                              |
| hospital_id     | Hospital identifier                          |
| hospital_name   | Hospital name                                |
| valid_from      | Beginning of the recorded version's validity |
| valid_to        | End of the recorded version's validity       |
| is_current      | Current-version indicator                    |

**Design justification**

HealthTech requires historical provider department assignments to be preserved.

The provider dimension will use Slowly Changing Dimension Type 2 to maintain department assignment versions.

Department and hospital attributes will be stored directly within the provider dimension, deliberately denormalizing descriptive information to simplify analytical access.

This does not establish that current department assignments were historically valid.

The recorded encounter department must remain separately distinguishable from the provider's department assignment. Where historical assignment information cannot be established, the reporting model must not substitute current provider information.

Detailed validity rules, historical limitations, unresolved associations and SCD Type 2 loading behavior are defined in the accepted [provider history design](provider_history_design.md).

### 2.5 Visit Type Dimension — `dim_visit_type`

**Grain:** One row per recorded visit category, plus an unknown member.

**Source:** `clinical.encounters.visit_type`

| Attribute          | Purpose                    |
| ------------------ | -------------------------- |
| visit_type_key     | Surrogate key              |
| visit_type         | Recorded visit category    |
| standardized_label | Consistent reporting label |

The known visit categories are:

- Outpatient.
- Inpatient.
- Emergency.

**Design justification**

This dimension provides consistent visit-type classifications for the monthly specialty activity report.

Unexpected or missing visit types must remain distinguishable rather than being silently assigned to an existing category.

### 2.6 Diagnosis Dimension — `dim_diagnosis`

**Grain:** One row per distinct recorded diagnosis code.

**Source:** `clinical.diagnoses`

| Attribute         | Purpose                    |
| ----------------- | -------------------------- |
| diagnosis_key     | Surrogate key              |
| icd10_code        | Recorded diagnosis code    |
| icd10_description | Recorded descriptive label |

**Design justification**

This dimension supports diagnosis-procedure combination reporting.

The diagnosis code identifies the reporting category rather than the individual source diagnosis record.

Repeated occurrences of the same code will reference the appropriate diagnosis dimension member.

Original codes will be preserved. Unverified punctuation variants will not automatically be merged into a single clinical concept.

Conflicting descriptions, if encountered, must be handled using a documented transformation rule rather than an arbitrary selection.

### 2.7 Procedure Dimension — `dim_procedure`

**Grain:** One row per distinct recorded procedure code.

**Source:** `clinical.procedures`

| Attribute       | Purpose                    |
| --------------- | -------------------------- |
| procedure_key   | Surrogate key              |
| cpt_code        | Recorded procedure code    |
| cpt_description | Recorded descriptive label |

**Design justification**

The procedure dimension supports diagnosis-procedure combination reporting.

Individual procedure occurrences will be associated with their procedure dimension members through the encounter-procedure bridge.

Recorded codes will be preserved, and clinical validity will not be assumed without authoritative reference information.

## 3. Dimension-to-Fact Relationships

| Dimension      | Encounter fact | Billing fact | Diagnosis bridge | Procedure bridge |
| -------------- | -------------- | ------------ | ---------------- | ---------------- |
| dim_date       | Yes            | Yes          | No               | No               |
| dim_specialty  | Yes            | Yes          | No               | No               |
| dim_patient    | Yes            | No           | No               | No               |
| dim_provider   | Yes            | No           | No               | No               |
| dim_visit_type | Yes            | No           | No               | No               |
| dim_diagnosis  | Through bridge | No           | Yes              | No               |
| dim_procedure  | Through bridge | No           | No               | Yes              |

Both fact tables will share the date and specialty dimensions.

The billing fact will obtain specialty attribution through its associated source encounter during transformation, allowing financial reporting to use the specialty dimension directly.

## 4. Additional Descriptive Attributes

Not every source attribute requires an independent dimension.

The following treatment is adopted for the initial reporting model:

| Attribute                        | Proposed location |
| -------------------------------- | ----------------- |
| Provider department assignment   | dim_provider      |
| Provider hospital information    | dim_provider      |
| Recorded encounter department ID | fact_encounter    |
| Admission source                 | fact_encounter    |
| Discharge disposition            | fact_encounter    |
| Payer type                       | fact_billing      |
| Payment status                   | fact_billing      |

The recorded encounter department represents an event-level observation and must not be confused with an effective-dated provider assignment.

Separate department, hospital, payer-type and payment-status dimensions are not required for the initial reporting scope.

This decision may be revisited if additional reporting requirements justify independent dimensions.

## 5. Deliberate Denormalization

The reporting model deliberately denormalizes selected descriptive information.

Examples include:

- Storing department and hospital descriptions directly in the provider dimension.
- Storing calendar attributes together in the date dimension.
- Storing clinical codes and their descriptive labels within their respective dimensions.
- Assigning specialty directly to the billing fact during transformation instead of requiring every financial report to join through encounters.

These decisions simplify analytical queries and reduce unnecessary reporting joins.

The trade-offs include repeated descriptive information, additional storage and responsibility for maintaining consistency during refreshes.

Performance improvements must be demonstrated through benchmarking rather than assumed.

## 6. Missing and Unmatched Relationships

Reporting dimensions must accommodate unresolved source relationships without silently removing encounter or billing facts.

The loading process will preserve original source identifiers where necessary for traceability.

Unknown dimension members must not be interpreted as confirmed identities, specialties or historical assignments.

Missing values and unresolved relationships will remain visible through data-quality reporting.

## 7. Implementation Boundary

This document establishes the logical dimension design.

The following were deferred at Phase 3.4; the accepted [reporting model](reporting_model.md), [reporting ERD](reporting_erd.md), [bridge design](bridge_design.md), [provider history design](provider_history_design.md) and [refresh design](refresh_design.md) now consolidate the subsequent decisions. Physical index selection remains an implementation task:

- Physical column data types.
- Primary and foreign key constraints.
- Unique constraints.
- Indexes.
- Detailed bridge-table design.
- Provider history and SCD Type 2 rules.
- Pre-computation and refresh strategy.

No reporting DDL has been created or executed.

The original clinical database and source data remain unchanged.
