# HealthTech Analytics — Schema Risk Hypotheses

## 1. Objective

Identify potential data quality problems permitted by the existing clinical schema before investigating the loaded records.

This assessment follows the six schema-analysis questions described in Chapter 4.1 of the DE04 learning material.

## 2. Schema Risk Hypotheses

### H01 — Unenforced Relationships

**Observation:** Ten logical relationships have been identified, but no foreign key constraints are declared.

**Hypothesis:** The clinical dataset may contain orphaned references.

**Potential impact:** Records may be excluded from reports, incorrectly attributed or associated with nonexistent entities.

**Validation approach:** Compare child reference values against their corresponding parent primary keys.

### H02 — Missing Critical Values

**Observation:** Of the 50 source columns, 42 permit NULL values. Only the eight primary key columns are non-nullable.

**Hypothesis:** Reporting-critical columns may contain missing values.

**Potential impact:** Incomplete encounter counts, unreliable readmission calculations, missing specialty attribution and incomplete financial reporting.

**Validation approach:** Measure NULL counts and proportions for relevant columns. Investigate the business meaning of missing values before classifying them as errors.

### H03 — Inconsistent Categorical Values

**Observation:** Several categorical attributes and medical codes are stored as unconstrained text.

**Hypothesis:** Different representations of the same business category may exist.

**Potential impact:** Fragmented reporting groups, misleading counts and inconsistent clinical or financial classifications.

**Validation approach:** Examine distinct categorical values, their frequencies and potentially equivalent representations.

### H04 — Inconsistent Repeated Information

**Observation:** Hospital names are repeated in departments, while specialty identifiers exist in both providers and encounters.

**Hypothesis:** Repeated information may contain conflicting values.

**Potential impact:** Incorrect hospital or specialty attribution.

**Validation approach:** Compare hospital names associated with the same hospital identifier and compare encounter specialties against provider specialties.

Differences must be investigated before being classified as errors.

### H05 — Duplicate Business Entities or Records

**Observation:** Every source table has a primary key, but no additional UNIQUE constraints were identified.

**Hypothesis:** Multiple records may represent the same business entity or transaction despite having different primary keys.

**Potential impact:** Inflated encounter, patient, diagnosis, procedure or financial metrics.

**Validation approach:** Investigate duplicate business identifiers and repeated record combinations where appropriate.

Legitimate repeated clinical and financial activities must not be automatically treated as duplicates.

### H06 — Historical and Temporal Limitations

**Observation:** Providers store only their current department. Encounter department information was introduced partway through the extract. The schema has no explicit chronological validation constraints or payment dates.

**Hypothesis:** Historical department information may be incomplete, and temporal inconsistencies may exist.

**Potential impact:** Incorrect historical attribution, unreliable readmission rates and limitations in monthly financial reporting.

**Validation approach:** Examine department information completeness over time, investigate historical department differences and validate chronological consistency.

## 3. Initial Investigation Priorities

The following hypotheses have been selected for early investigation:

- H01 — Orphaned patient references.
- H04 — Differences between encounter and provider specialties.
- H06 — Availability of historical encounter department information.

These were selected because of their relevance to the four reporting requirements and the mandatory provider department history requirement.

## 4. Status

All hypotheses are based on structural observations from the supplied schema and completed metadata inspection.

Their actual occurrence, frequency, business impact and risk severity have not yet been established.

Investigation queries have been prepared but not executed during this task.

No changes have been made to the clinical database.

Final findings and risk ratings will be supported by measured evidence during relationship validation and detailed data quality diagnosis.
