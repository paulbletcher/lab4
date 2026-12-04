# HealthTech Analytics — Logical Relationship Analysis

## 1. Objective

Identify the logical relationships between the eight clinical tables before validating them against the loaded dataset.

The relationships were inferred from the supplied schema and confirmed column definitions.

## 2. Relationship Inventory

| Parent Table | Child Table | Connecting Column | Potential Cardinality |
| ------------ | ----------- | ----------------- | --------------------- |
| patients     | encounters  | patient_id        | 1:M                   |
| providers    | encounters  | provider_id       | 1:M                   |
| departments  | encounters  | department_id     | 1:M                   |
| specialties  | encounters  | specialty_id      | 1:M                   |
| specialties  | providers   | specialty_id      | 1:M                   |
| departments  | providers   | department_id     | 1:M                   |
| encounters   | diagnoses   | encounter_id      | 1:M                   |
| encounters   | procedures  | encounter_id      | 1:M                   |
| providers    | procedures  | provider_id       | 1:M                   |
| encounters   | billing     | encounter_id      | 1:M                   |

## 3. Cardinality and Optionality

All ten logical relationships use a primary key in the parent table and a corresponding integer reference column in the child table.

The child reference columns are nullable and have no declared foreign key or uniqueness constraints.

The source schema therefore permits:

- A parent record to have zero or many child records.
- A child record to match zero or one parent record.
- Missing child reference values.
- Child references that do not correspond to existing parent records.

These characteristics describe what the schema permits, not the observed completeness or multiplicity of the loaded data.

## 4. Important Relationship Observations

### Patients and Encounters

This relationship supports distinct patient counts and the identification of subsequent encounters for readmission calculations.

Missing or invalid patient references could affect both reports.

### Providers and Encounters

Both tables contain specialty and department identifiers. Differences between them require investigation before being classified as errors.

### Departments and Encounters

The encounter department identifier was introduced partway through the extract period.

Missing historical department identifiers may therefore reflect a system limitation rather than a data entry error.

Historical encounter department information may provide evidence of previous provider assignments, but its reliability must be established.

### Specialties and Encounters

The encounter specialty identifier is a denormalized copy written by the front end.

Its reliability is important because specialty attribution affects activity, readmission and revenue reporting.

### Specialties and Providers

Each provider record can store one specialty identifier.

The schema does not contain a separate history of provider specialty assignments.

### Departments and Providers

The provider record stores only the current department assignment.

Historical reports cannot reliably use the current provider department to represent past assignments.

The reporting layer must maintain provider department history going forward.

### Encounters, Diagnoses and Procedures

An encounter can contain multiple diagnosis and procedure records.

Diagnoses and procedures are indirectly associated through their shared encounter.

Joining these tables can multiply rows and inflate unrelated measures, including encounter counts and financial amounts.

Co-occurrence does not establish a direct clinical treatment relationship.

### Providers and Procedures

Procedure records contain their own provider identifiers.

A procedure provider may legitimately differ from the provider associated with the overall encounter.

### Encounters and Billing

The schema permits multiple billing records per encounter.

The actual multiplicity and business meaning of these records must be investigated before financial aggregation.

## 5. Validation Requirements

All ten logical relationships will be validated using read-only SQL.

Validation will distinguish between:

- Valid parent references.
- NULL references.
- Orphaned non-NULL references.
- Parents without associated child records.
- Actual child record multiplicity where relevant.

Particular attention will be given to relationships that directly affect the four required reports.

## 6. Conclusion

Ten direct logical relationships have been identified across the eight clinical tables.

The encounters table is central to clinical activity, diagnoses, procedures, readmissions and financial reporting.

None of the identified relationships are enforced through foreign key constraints.

The final source ERD will be developed after relationship validation so that its annotations reflect measured evidence rather than assumptions.

No source data or database structures were modified during this analysis.
