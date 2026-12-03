# HealthTech Analytics — Fact-Table Grain Definitions

**Status:** Accepted — Phase 3 design  
**Date:** 2026-12-03

## 1. Purpose

This document defines what one row represents in each proposed fact table within the HealthTech reporting database.

The grain is established before implementation to prevent different business processes from being mixed into the same table and to avoid double-counting encounter activity and financial measures.

These are logical design definitions. They do not represent implemented PostgreSQL tables.

## 2. Fact Table 1 — Encounter Fact

**Proposed table:** `fact_encounter`

**Source:** `clinical.encounters`

**Declared grain:**

One row represents one unique clinical encounter identified by `encounter_id`.

### Purpose

This fact table will support:

- Monthly Specialty Activity.
- Readmission Rates by Specialty.

### Design rules

- Each source encounter will appear once.
- Multiple diagnoses, procedures or billing records must not create additional encounter fact rows.
- Encounter counts will be calculated from the encounter records.
- Distinct patient counts will use verified patient identities, following the adopted rule in Section 6.2 of `business_requirements.md`.
- Specialty attribution will use the encounter's recorded specialty, following Section 6.1.
- Missing or unmatched specialty references will remain unknown or unattributed rather than being silently excluded.

Readmission eligibility and outcomes will follow the adopted rules in Section 6.3. The accepted [refresh design](refresh_design.md) and [reporting model](reporting_model.md) store eligibility and outcome indicators in `fact_encounter` and numerator/denominator counts in `agg_specialty_readmission`.

## 3. Fact Table 2 — Billing Fact

**Proposed table:** `fact_billing`

**Source:** `clinical.billing`

**Declared grain:**

One row represents one unique billing record identified by `billing_id`.

### Purpose

This fact table will support:

- Monthly Revenue by Specialty.

### Design rules

- Each billing record will remain an independent fact row.
- Multiple billing records associated with one encounter will not be combined into one row.
- `charge_amount` and `paid_amount` will remain separate measures.
- `billed_at` will be used as the reporting date for both measures.
- Billing records with missing or unmatched encounter references will remain represented with unknown or unattributed specialty information.
- Missing financial amounts will not automatically be converted to zero.
- Negative charges and payments exceeding charges will be preserved as recorded.

Financial reporting will follow Section 6.4 of `business_requirements.md`.

## 4. Diagnosis and Procedure Relationship Structures

The diagnosis-procedure report requires a separate treatment of the many-to-many relationships between encounters, diagnoses and procedures.

Two logical bridge structures are proposed.

### Encounter-Diagnosis Bridge

**Proposed table:** `bridge_encounter_diagnosis`

**Grain:** One row represents one distinct encounter-diagnosis code association.

- Both primary and secondary diagnoses will be included.
- Repeated diagnosis codes within the same encounter will not inflate combination counts.
- Missing or unmatched records will follow Section 6.5.

### Encounter-Procedure Bridge

**Proposed table:** `bridge_encounter_procedure`

**Grain:** One row represents one distinct encounter-procedure code association.

- All recorded procedures will be considered.
- Repeated procedure codes within the same encounter will not inflate combination counts.
- Missing or unmatched records will follow Section 6.5.

### Combination calculation

Diagnosis-procedure combinations will be derived by associating the two bridge structures through their shared encounter.

Each distinct diagnosis-procedure code pair will contribute only once per encounter.

The final metric will count distinct encounters for each combination.

Diagnosis-procedure relationships will remain separate from billing measurements to prevent financial amounts from being multiplied through one-to-many joins.

The accepted [bridge design](bridge_design.md) and [reporting model](reporting_model.md) now define the bridge columns, composite keys and foreign key relationships.

## 5. Reporting Coverage

| Business report                      | Proposed reporting structure                        |
| ------------------------------------ | --------------------------------------------------- |
| Monthly Specialty Activity           | `fact_encounter`                                    |
| Diagnosis and Procedure Combinations | Encounter-diagnosis and encounter-procedure bridges |
| Readmission Rates                    | `fact_encounter`                                    |
| Monthly Revenue by Specialty         | `fact_billing`                                      |

## 6. Design Considerations

Separate fact tables are necessary because encounter activity and billing transactions represent different business processes and have different grains.

Using one mixed-grain fact table could result in:

- Inflated encounter counts.
- Repeated patient counts.
- Duplicated financial measures.
- Loss of individual billing-record detail.

The proposed design keeps these processes independent while allowing them to share appropriate dimensions in the reporting model.

## 7. Decisions Deferred

The following decisions were deferred at Phase 3.3 and have since been documented in the accepted [dimension design](dimension_design.md), [bridge design](bridge_design.md), [provider history design](provider_history_design.md), [refresh design](refresh_design.md) and [consolidated reporting model](reporting_model.md):

- Dimension tables and their attributes.
- Surrogate key design.
- Fact-table foreign key relationships.
- Physical bridge-table structure and constraints.
- Provider department history using SCD Type 2.
- Pre-computed reporting structures.
- Refresh and concurrency strategy.

No reporting DDL has been created or executed as part of this decision.

The original clinical database and its source data remain unchanged.
