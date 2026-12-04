```mermaid
    erDiagram

        SPECIALTIES {
            int specialty_id PK
            text specialty_name
        }

        DEPARTMENTS {
            int department_id PK
            text department_name
            int hospital_id
            text hospital_name
        }

        PROVIDERS {
            int provider_id PK
            text full_name
            int specialty_id
            int department_id
            text npi
            boolean active
            date hired_at
        }

        PATIENTS {
            int patient_id PK
            text first_name
            text last_name
            date date_of_birth
            text sex
            text city
            text region
            date registered_at
        }

        ENCOUNTERS {
            int encounter_id PK
            int patient_id
            int provider_id
            int department_id
            text visit_type
            date admission_date
            date discharge_date
            text admission_source
            text discharge_disposition
            int specialty_id
        }

        DIAGNOSES {
            int diagnosis_id PK
            int encounter_id
            text icd10_code
            text icd10_description
            boolean is_primary
            date diagnosed_at
        }

        PROCEDURES {
            int procedure_id PK
            int encounter_id
            text cpt_code
            text cpt_description
            date performed_at
            int provider_id
        }

        BILLING {
            int billing_id PK
            int encounter_id
            numeric charge_amount
            text payer_type
            date billed_at
            numeric paid_amount
            text payment_status
        }

        SPECIALTIES o|..o{ PROVIDERS : "specialty_id - not yet tested"
        DEPARTMENTS o|..o{ PROVIDERS : "department_id - not yet tested"

        PROVIDERS o|..o{ ENCOUNTERS : "provider_id - not yet tested"
        DEPARTMENTS o|..o{ ENCOUNTERS : "department_id - not yet tested"
        SPECIALTIES o|..o{ ENCOUNTERS : "specialty_id - 100% valid"
        PATIENTS o|..o{ ENCOUNTERS : "patient_id - 95 orphans"

        ENCOUNTERS o|..o{ DIAGNOSES : "encounter_id - 100% valid"
        ENCOUNTERS o|..o{ PROCEDURES : "encounter_id - 100% valid"
        PROVIDERS o|..o{ PROCEDURES : "provider_id - not yet tested"
        ENCOUNTERS o|..o{ BILLING : "encounter_id - 311 orphans"
```

## ERD Interpretation

The diagram represents the existing clinical source schema, consisting of eight tables and ten inferred logical relationships.

### Notation

- PK: Declared primary key.
- Zero or one: A child record can match at most one parent record.
- Zero or many: A parent record may have multiple associated child records.
- Dashed relationship lines: Non-identifying relationships.

All relationships are logical and are not enforced by foreign key constraints in the source database.

The cardinalities represent what the source schema permits. They do not establish the actual distribution of child records per parent.

### Relationship Validation Evidence

| Relationship             | Valid reference rate | Orphaned references |
| ------------------------ | -------------------: | ------------------: |
| Patients → Encounters    |               99.93% |                  95 |
| Specialties → Encounters |              100.00% |                   0 |
| Encounters → Diagnoses   |              100.00% |                   0 |
| Encounters → Procedures  |              100.00% |                   0 |
| Encounters → Billing     |               99.77% |                 311 |

No NULL references were identified in the five tested relationships.

The remaining five relationships have been inferred from the source schema but have not yet been independently validated.

### Important Structural Limitations

- No declared foreign key constraints exist.
- Provider department assignments represent current assignments only.
- Historical encounter department information may be incomplete.
- Hospital information is repeated within the departments table.
- Encounter specialty information is stored as a denormalized copy.
- Diagnoses and procedures are associated indirectly through encounters.

### Scope

This ERD represents the source database as supplied. It does not introduce proposed reporting tables, additional constraints or structural improvements.

Detailed validation results are available in `relationship_validation.md`.
