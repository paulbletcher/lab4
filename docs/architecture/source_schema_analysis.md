# HealthTech Analytics — Source Schema Analysis

## 1. Overview

The source clinical database consists of eight tables under the `clinical` schema.

The database was created using the instructor's supplied `schema.sql` and populated using the supplied `load.sql`.

Schema inspection was performed using PostgreSQL's `information_schema` views and the `pg_indexes` system view.

## 2. Table Inventory

| Table       | Number of Columns | Primary Key        |
| ----------- | ----------------: | ------------------ |
| billing     |                 7 | billing_id         |
| departments |                 4 | department_id      |
| diagnoses   |                 6 | diagnosis_id       |
| encounters  |                10 | encounter_id       |
| patients    |                 8 | patient_id         |
| procedures  |                 6 | procedure_id       |
| providers   |                 7 | provider_id        |
| specialties |                 2 | specialty_id       |
| **Total**   |            **50** | **8 primary keys** |

All eight expected tables were confirmed in the running PostgreSQL database.

## 3. Column and Data Type Findings

The database uses five data types:

- INTEGER: Identifiers.
- TEXT: Names, descriptions and categorical values.
- DATE: Clinical and administrative dates.
- NUMERIC: Financial amounts.
- BOOLEAN: True/false attributes.

All eight primary key columns are non-nullable.

All other inspected columns permit NULL values.

No column defaults were reported during inspection.

## 4. Constraint Findings

### Primary Keys

Eight primary key constraints were confirmed, one for each table.

Each primary key consists of a single column.

### Foreign Keys

No foreign key constraints were found in the clinical schema.

This means PostgreSQL does not enforce the logical relationships between the clinical tables through foreign key constraints.

Orphaned references may therefore be possible.

### UNIQUE and CHECK Constraints

No additional UNIQUE constraints or business-rule CHECK constraints were identified.

The constraint inspection returned eight NOT NULL-related CHECK entries corresponding to the primary key columns.

These do not represent additional business validation rules.

## 5. Index Findings

Eight indexes were identified.

Each index supports the primary key of its respective table.

All eight indexes use the B-tree access method.

No additional indexes were identified.

The source schema therefore has no additional indexes specifically defined for common reporting joins or date-based filtering.

No indexes have been added or modified.

## 6. Important Structural Observations

The supplied schema contains several characteristics requiring further investigation:

1. The departments table stores hospital_name repeatedly alongside hospital_id, potentially introducing redundancy.

2. The providers table stores only the provider's current department_id. Historical department assignments are not maintained.

3. The encounters table contains department_id, which was introduced partway through the extract period. Earlier encounters may not have this information.

4. The encounters table stores specialty_id as a denormalized copy written by the front end.

5. The patients table stores sex as free text, with coding differences possible across systems.

6. Diagnosis codes are entered manually in more than one system, potentially creating inconsistent coding.

7. Several columns required for reporting, including patient identifiers, dates, specialty identifiers and financial amounts, permit NULL values.

These are structural observations and potential risks. They have not all been confirmed as actual data quality problems.

## 7. Implications for Reporting

The source database requires additional investigation before it can reliably support the four reporting requirements.

Particular attention is required for:

- Validating logical relationships between tables.
- Identifying orphaned references.
- Investigating missing values.
- Understanding inconsistencies between provider and encounter specialties.
- Evaluating the reliability of historical department information.
- Preventing duplicate financial and clinical aggregations.
- Assessing reporting performance without modifying the clinical database.

## 8. Inspection Status

The following structural checks were completed:

| Check                                 | Result                                   |
| ------------------------------------- | ---------------------------------------- |
| Identify source tables                | 8 tables confirmed                       |
| Inspect columns and data types        | 50 columns inspected                     |
| Identify primary keys                 | 8 confirmed                              |
| Identify foreign keys                 | 0 found                                  |
| Identify UNIQUE and CHECK constraints | No additional business constraints found |
| Inspect existing indexes              | 8 primary-key indexes found              |

## 9. Conclusion

The clinical database has a clearly identifiable structure with eight tables and eight primary keys.

However, it has no declared foreign keys, no additional indexes and very limited database-level business validation.

These characteristics do not automatically mean the database contains incorrect records. They indicate areas that require further investigation.

The next stage will identify logical relationships and validate them using read-only SQL queries.

No source tables, records, constraints or indexes were modified during this inspection.

## Existing Clinical Database Design

The HealthTech clinical database is designed primarily to record day-to-day clinical activities and maintain information about patients, healthcare providers, departments, specialties, encounters, diagnoses, procedures and billing.

The database contains eight tables:

1. **Patients:** Stores patient demographic and registration information.
2. **Providers:** Stores healthcare provider information, including their current specialty and department assignments.
3. **Specialties:** Stores the available medical specialties.
4. **Departments:** Stores department information and associated hospital details.
5. **Encounters:** Records patient visits, including admission dates, discharge dates, visit types, providers and specialties.
6. **Diagnoses:** Stores diagnoses associated with clinical encounters.
7. **Procedures:** Records procedures associated with encounters and providers.
8. **Billing:** Stores billing charges, payments and payment statuses associated with encounters.

### Design Characteristics

The source database uses single-column primary keys to uniquely identify records in all eight tables. However, it does not declare foreign key constraints or additional indexes beyond the primary-key indexes.

Relationships between tables therefore exist as logical relationships that require independent validation.

The encounters table acts as an important central point because it connects patients, providers, departments and specialties with diagnoses, procedures and billing activities.

The source also contains some denormalized information. For example, hospital names are repeated in the departments table, and specialty information is stored in encounters as a copied value.

Provider records retain current department assignments but do not preserve a complete history of previous assignments.

### Transactional Design and Reporting Requirements

The clinical database is primarily designed to record clinical activities and maintain operational information. Its structure supports the organization of individual clinical records across related tables.

However, HealthTech's leadership requires analytical reports involving monthly specialty activity, diagnosis-procedure combinations, readmission rates and revenue.

Producing these reports from the existing source requires joining several tables and performing repeated aggregations.

A separate reporting layer can organize frequently accessed information into structures better suited to analytical queries.

Deliberate denormalization may reduce repeated joins and improve reporting performance. However, the reporting layer must include controlled data refreshes and validation mechanisms to maintain consistency.

The original clinical database will remain unchanged.
