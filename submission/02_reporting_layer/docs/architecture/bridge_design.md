# HealthTech Analytics — Bridge-Table Design

**Status:** Accepted — Phase 3.5  
**Date:** 2026-12-03

## 1. Purpose

The reporting model must support multiple diagnoses and procedures associated with a single clinical encounter without changing the declared encounter fact grain or inflating financial measurements.

The design adopts two independent bridge tables to represent these many-to-many relationships.

## 2. Encounter-Diagnosis Bridge

**Table:** `bridge_encounter_diagnosis`

**Grain:** One row per distinct encounter-diagnosis code association.

**Source:** `clinical.diagnoses`

| Column        | Role                                   |
| ------------- | -------------------------------------- |
| encounter_key | Foreign key referencing fact_encounter |
| diagnosis_key | Foreign key referencing dim_diagnosis  |

**Composite primary key:** (`encounter_key`, `diagnosis_key`)

### Transformation rules

- Include both primary and secondary diagnoses.
- Map source encounter identifiers to reporting encounter keys.
- Map recorded diagnosis codes to diagnosis dimension keys.
- Represent each distinct encounter-diagnosis code association once.
- Exclude records with missing codes or unmatched encounter references from the bridge.
- Preserve original diagnosis codes without automatically merging unverified formatting variants.
- Retain excluded records and unresolved relationships as data-quality evidence.

## 3. Encounter-Procedure Bridge

**Table:** `bridge_encounter_procedure`

**Grain:** One row per distinct encounter-procedure code association.

**Source:** `clinical.procedures`

| Column        | Role                                   |
| ------------- | -------------------------------------- |
| encounter_key | Foreign key referencing fact_encounter |
| procedure_key | Foreign key referencing dim_procedure  |

**Composite primary key:** (`encounter_key`, `procedure_key`)

### Transformation rules

- Include all recorded procedures with usable codes and valid encounter relationships.
- Map source encounter identifiers to reporting encounter keys.
- Map recorded procedure codes to procedure dimension keys.
- Represent each distinct encounter-procedure code association once.
- Exclude incomplete or unmatched relationships from the bridge while retaining data-quality evidence.
- Preserve original procedure codes.

## 4. Relationship Structure

```mermaid
erDiagram
    FACT_ENCOUNTER ||--o{ BRIDGE_ENCOUNTER_DIAGNOSIS : has
    DIM_DIAGNOSIS ||--o{ BRIDGE_ENCOUNTER_DIAGNOSIS : describes

    FACT_ENCOUNTER ||--o{ BRIDGE_ENCOUNTER_PROCEDURE : has
    DIM_PROCEDURE ||--o{ BRIDGE_ENCOUNTER_PROCEDURE : describes

    FACT_ENCOUNTER {
        bigint encounter_key PK
        integer encounter_id UK
    }

    DIM_DIAGNOSIS {
        integer diagnosis_key PK
        text icd10_code UK
    }

    DIM_PROCEDURE {
        integer procedure_key PK
        text cpt_code UK
    }

    BRIDGE_ENCOUNTER_DIAGNOSIS {
        bigint encounter_key PK,FK
        integer diagnosis_key PK,FK
    }

    BRIDGE_ENCOUNTER_PROCEDURE {
        bigint encounter_key PK,FK
        integer procedure_key PK,FK
    }
```

The illustrated key types follow the approved [consolidated reporting model](reporting_model.md) and [reporting ERD](reporting_erd.md). The earlier provisional clinical-code key types were aligned during Phase 3.8; the bridge grains and constraints are unchanged.

## 5. Diagnosis-Procedure Combination Calculation

Diagnosis and procedure associations will be paired through their shared encounter key.

Each distinct diagnosis-procedure code pair will contribute once per encounter.

The final reporting metric is the number of distinct encounters containing each diagnosis-procedure combination.

Encounters without either a diagnosis or procedure association will not contribute to combination counts, but their encounter fact records will remain available for other reporting requirements.

## 6. Double-Counting Prevention

The bridge tables will use composite primary keys to prevent repeated encounter-code associations.

They will not contain:

- Billing charges or recorded payments.
- Encounter-level financial measurements.
- Independent surrogate bridge identifiers.

Financial reporting will use fact_billing independently of the diagnosis and procedure bridges.

Encounter-level measures must not be summed directly after joining to multiple bridge records without accounting for the resulting row multiplication.

## 7. Evidence Supporting the Design

The Phase 2 investigation established:

| Measurement                                            |   Count |
| ------------------------------------------------------ | ------: |
| Raw diagnosis-procedure joined occurrences             | 237,018 |
| Distinct encounter-code pair occurrences               | 235,126 |
| Redundant pair occurrences                             |   1,892 |
| Distinct network-wide diagnosis-procedure combinations |     555 |

The proposed design eliminates repeated code associations for combination reporting without modifying or deleting original clinical records.

## 8. Trade-offs and Limitations

Separate bridges preserve independent diagnosis and procedure associations and allow both relationships to be analyzed independently.

However:

- Calculating diagnosis-procedure combinations still requires pairing the two bridge structures.
- The bridge grain does not preserve individual diagnosis or procedure occurrence details.
- Repeated occurrences of the same code are intentionally represented once for this analytical purpose.
- A diagnosis-procedure combination indicates co-occurrence within an encounter, not a confirmed treatment relationship.

Expensive combination calculations may be pre-computed separately during the reporting optimization design.

## 9. Implementation Boundary

This document establishes the accepted logical bridge design.

Physical table creation, foreign key enforcement, indexing, loading and validation will occur during subsequent implementation phases.

The original clinical database and source data remain unchanged.
