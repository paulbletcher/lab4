# Source Schema Normalization Assessment

## Check 1 — Hospital Name Consistency

**Table:** `clinical.departments`

**Expected functional dependency:** `hospital_id` → `hospital_name`

### Validation Results

| Measurement                       | Result |
| --------------------------------- | -----: |
| Total hospitals with recorded IDs |      3 |
| Hospitals with consistent names   |      3 |
| Hospitals with inconsistent names |      0 |
| Hospitals without names           |      0 |

### Finding

All three identified hospital IDs are associated with exactly one distinct non-NULL hospital name. No conflicting hospital names were identified.

However, storing hospital names alongside department records introduces a transitive dependency, assuming each hospital ID determines one hospital name. This creates a structural 3NF violation and exposes the table to insertion, update and deletion anomalies.

### Reporting implication

Although no conflicting hospital names were detected, repeated hospital information creates a risk of inconsistent hospital-level reporting if hospital names are updated unevenly across department records.

### Limitation

This check does not detect departments with NULL hospital IDs or hospitals with partially missing names.

**Status:** Validated — structural normalization issue identified, but no conflicting names detected.


## Check 2 — Hospital Information Completeness and Redundancy

**Table:** `clinical.departments`

**Expected functional dependency:** `hospital_id` → `hospital_name`, assuming each hospital ID identifies one hospital with one name in the relevant period.

### Validation Results

| Measurement                                         | Result |
| --------------------------------------------------- | -----: |
| Total departments                                   |     33 |
| Departments with NULL hospital IDs                  |      0 |
| Departments with NULL hospital names                |      0 |
| Departments with blank hospital names               |      0 |
| Departments with complete hospital information      |     33 |
| Distinct complete hospital ID and name combinations |      3 |
| Redundant hospital information occurrences          |     30 |

### Finding

All 33 departments have a recorded hospital ID and a nonblank hospital name. The 33 complete records contain three distinct hospital ID/name pairs, giving 33 − 3 = 30 redundant occurrences of hospital information. These are repeated hospital details across department records, not evidence of duplicate department records.

Complete information requires a non-NULL hospital ID and a name that is neither NULL, empty nor whitespace-only. Blank-name counts exclude NULL names. Nonblank names are compared exactly using PostgreSQL's `C` collation, preserving case and surrounding whitespace.

### Reporting implication

Repeated hospital details create a structural risk of inconsistent hospital grouping if shared names are changed unevenly. No such inconsistency was found by Check 1. The assumed dependency creates the transitive path `department_id` → `hospital_id` → `hospital_name`.

### Limitation

Completeness and repetition do not establish that hospital identifiers or names are correct. Missing-value counts can overlap and should not be added as independent categories. This check does not detect duplicate business departments or prove that insertion, update or deletion anomalies have occurred.

**Status:** Validated — complete hospital information and repeated hospital details confirmed; structural 3NF risk under the stated dependency, with no observed conflicting names.

## Check 3 — ICD-10 Code and Description Consistency

**Table:** `clinical.diagnoses`

**Expected functional dependency:** `icd10_code` → `icd10_description`, if a code has one authoritative description within a defined terminology version and context. This is a business assumption being investigated.

### Validation Results

| Measurement                                            |  Result |
| ------------------------------------------------------ | ------: |
| Total diagnosis records                                | 255,612 |
| Records with NULL or blank ICD-10 codes                |       0 |
| Records with NULL or blank descriptions                |       0 |
| Distinct nonblank ICD-10 codes                         |      37 |
| Codes with exactly one distinct nonblank description   |      37 |
| Codes with multiple distinct nonblank descriptions     |       0 |
| Codes without any nonblank description                 |       0 |
| Diagnosis records for codes with multiple descriptions |       0 |

### Finding

All 255,612 diagnosis records have nonblank codes and descriptions. Each of the 37 distinct nonblank ICD-10 codes has exactly one distinct nonblank description. The code categories reconcile: 37 = 37 + 0 + 0.

NULL, empty and whitespace-only strings are treated as missing. Other values retain their exact text: case, spelling and surrounding whitespace differences remain distinct under `C` collation. Missing codes are excluded from code groups; missing descriptions are excluded from distinct-description counts. The affected-record measure includes every record carrying a code with multiple descriptions, even if that record's own description is missing.

### Reporting implication

No exact description differences were found within the observed code groups. This supports consistent labels for diagnosis-procedure combination reporting. Repeating a description in diagnosis records still creates a potential transitive dependency, `diagnosis_id` → `icd10_code` → `icd10_description`, if the assumed terminology rule holds.

### Limitation

The check does not establish clinical correctness, code validity or a universal functional dependency beyond the loaded dataset. Terminology versions, spelling differences and legitimate description variations require investigation if differences arise. Exact textual variation would not by itself prove an incorrect diagnosis or a normalization violation.

**Status:** Validated — no exact description inconsistencies detected; potential normalization risk remains conditional on terminology semantics.

## Check 4 — CPT Code and Description Consistency

**Table:** `clinical.procedures`

**Expected functional dependency:** `cpt_code` → `cpt_description`, if a code has one authoritative description within a defined terminology version and context. This is an assumption, not an established universal rule.

### Validation Results

| Measurement                                            |  Result |
| ------------------------------------------------------ | ------: |
| Total procedure records                                | 126,377 |
| Records with NULL or blank CPT codes                   |       0 |
| Records with NULL or blank descriptions                |       0 |
| Distinct nonblank CPT codes                            |      15 |
| Codes with exactly one distinct nonblank description   |      15 |
| Codes with multiple distinct nonblank descriptions     |       0 |
| Codes without any nonblank description                 |       0 |
| Procedure records for codes with multiple descriptions |       0 |

### Finding

All 126,377 procedure records have nonblank codes and descriptions. Each of the 15 distinct nonblank CPT codes has exactly one distinct nonblank description. The code categories reconcile: 15 = 15 + 0 + 0.

The missing-value and exact-text comparison rules are the same as Check 3. Missing codes do not form code groups, and missing descriptions do not count as distinct descriptions. The affected-record measure includes all records for any code with multiple descriptions.

### Reporting implication

No exact description differences were found within the observed CPT code groups, supporting consistent procedure labels in diagnosis-procedure combination reporting. Repeated descriptions create a potential transitive dependency, `procedure_id` → `cpt_code` → `cpt_description`, if the assumed terminology rule holds.

### Limitation

The check does not validate procedure codes against an authoritative terminology or establish that a procedure was clinically appropriate. Terminology versions, spelling and legitimate description variations may explain future textual differences. Description variation alone would not prove an incorrect code or a confirmed normalization violation.

**Status:** Validated — no exact description inconsistencies detected; potential normalization risk remains conditional on terminology semantics.

## Check 5 — Encounter and Provider Specialty Consistency

**Table:** `clinical.encounters` and `clinical.providers`

**Expected functional dependency:** `providers.provider_id` → `providers.specialty_id` describes the current provider record. Whether `encounters.provider_id` determines `encounters.specialty_id` across historical encounters is unestablished and is not assumed here.

### Validation Results

| Measurement                                        |  Result |
| -------------------------------------------------- | ------: |
| Total encounters                                   | 138,688 |
| Encounters with NULL provider IDs                  |       0 |
| Encounters with orphaned provider IDs              |     240 |
| Matched-provider encounters with missing specialty |       0 |
| Comparable encounters                              | 138,448 |
| Encounters with matching specialty IDs             | 137,051 |
| Encounters with different specialty IDs            |   1,397 |
| Comparable encounters with different specialties   |   1.01% |

### Finding

There are no NULL provider references, but 240 encounters reference provider IDs absent from the providers table. Among encounters with matching providers, none are missing either specialty identifier.

Of the 138,448 comparable encounters, 137,051 have matching specialty IDs and 1,397 have different IDs. The comparison follows hypothesis H04: a provider must match and both specialty IDs must be non-NULL.

The main categories reconcile:

- 138,688 = 0 NULL provider references + 240 orphaned provider references + 0 matched-provider encounters with missing specialty + 138,448 comparable encounters.
- 138,448 comparable encounters = 137,051 matching + 1,397 different specialties.
- Difference rate = 1,397 / 138,448 × 100 = 1.01%, rounded to two decimal places.

Integer identifiers are compared directly; text blank and whitespace rules do not apply. The percentage would be NULL if there were no comparable encounters.

### Reporting implication

Using encounter specialties versus current provider specialties can produce different specialty attribution in activity, readmission and revenue reporting. The 240 orphaned provider references are a confirmed referential integrity issue and would be excluded by an inner join to providers.

### Limitation

The 1,397 differences establish disagreement between recorded identifiers, not which value is correct. Encounter specialties may preserve historical or encounter-specific information, while provider specialties describe current records. This check does not validate either specialty ID against the specialties table, reconstruct provider history or establish a 3NF violation.

**Status:** Validated — orphaned provider references and specialty differences identified; the meaning of the differences requires further investigation.

## Check 6 — Potential Multi-Valued Diagnosis and Procedure Codes

**Table:** `clinical.diagnoses` and `clinical.procedures`

### Validation Results

| Measurement                                             |  Result |
| ------------------------------------------------------- | ------: |
| Total diagnosis records                                 | 255,612 |
| Diagnosis records with potential multi-value delimiters |       0 |
| Total procedure records                                 | 126,377 |
| Procedure records with potential multi-value delimiters |       0 |

### Finding

No diagnosis or procedure code contains a comma, semicolon or vertical bar. The SQL pattern `[,;|]` searches only code columns, counting each affected record once even if several delimiters appear. Normal decimal points in ICD-10 codes are excluded from the pattern, and description punctuation is not examined.

NULL, empty and whitespace-only codes do not match the pattern but remain included in total record counts. Checks 3 and 4 separately found no missing codes.

### Reporting implication

The tested delimiters provide no evidence of code lists that could obscure diagnosis-procedure combinations. This is limited evidence supporting the use of each recorded code value as a single grouping value, subject to further semantic validation.

### Limitation

Delimiter detection cannot conclusively establish atomic business values or 1NF compliance. Lists using other separators, malformed concatenations or other representations could be missed. If a delimiter were present, it would flag a potential issue requiring interpretation rather than confirm a list or a 1NF violation.

**Status:** Validated — no potential multi-value delimiters detected by the specified checks; atomicity remains a preliminary assessment.

## Preliminary Normalization Assessment

This assessment covers the supplied schema and measured evidence only. Scalar data types and single-column primary keys support structural 1NF, but do not guarantee atomic business values. The delimiter check covers code columns only.

All eight tables have declared single-column primary keys. Partial dependency on a proper subset of a declared primary key is therefore not an issue. This does not establish every possible business candidate key or functional dependency; final 2NF and 3NF conclusions remain subject to that review.

| Table | 1NF assessment | 2NF assessment | 3NF assessment | Reasoning |
| ----- | -------------- | -------------- | -------------- | --------- |
| `specialties` | Structurally consistent; business atomicity unverified. | No partial dependency on declared `specialty_id`. | No additional transitive dependency identified in this scope. | One declared identifier and one name; other business keys and dependencies remain unverified. |
| `departments` | Structurally consistent; business atomicity unverified. | No partial dependency on declared `department_id`. | Structural risk; violates 3NF if the assumed hospital dependency holds. | Hospital information is repeated 30 times beyond three distinct pairs. Names are consistent, but `hospital_id` may determine `hospital_name`. |
| `providers` | Structurally consistent; business atomicity unverified. | No partial dependency on declared `provider_id`. | No additional transitive dependency established in this scope. | Current department storage is a historical limitation, not by itself a normalization violation. Other business keys, including NPI, were not assessed. |
| `patients` | Structurally consistent; business atomicity unverified. | No partial dependency on declared `patient_id`. | No additional transitive dependency established in this scope. | Scalar demographic fields do not establish all business dependencies. No patient-level records were inspected. |
| `encounters` | Structurally consistent; business atomicity unverified. | No partial dependency on declared `encounter_id`. | Denormalization requires semantic review; a 3NF violation is unconfirmed. | Specialty is explicitly a copied value. There are 1,397 differences from current provider specialties, but historical or encounter-specific meaning may justify them. |
| `diagnoses` | No tested code delimiters; atomicity remains provisional. | No partial dependency on declared `diagnosis_id`. | Potential code-to-description transitive dependency. | All 37 codes have one observed description. A stable authoritative code/description rule could make repeated descriptions a 3NF issue. |
| `procedures` | No tested code delimiters; atomicity remains provisional. | No partial dependency on declared `procedure_id`. | Potential code-to-description transitive dependency. | All 15 codes have one observed description. Terminology semantics must establish whether the assumed dependency holds. |
| `billing` | Structurally consistent; business atomicity unverified. | No partial dependency on declared `billing_id`. | No additional transitive dependency established in this scope. | Billing multiplicity and financial business rules were not assessed here; earlier orphaned encounter references are an integrity issue. |

### Potential Insertion, Update and Deletion Anomalies

Under the hospital dependency assumption, inserting a hospital independently of any department is not naturally represented without a department row or placeholder. Renaming a hospital may require updating several department records; uneven updates could produce conflicting names. Deleting the last department for a hospital could remove its only stored hospital details. These are structural possibilities; the checks do not demonstrate that any such anomaly has occurred.

If codes determine authoritative descriptions in the relevant terminology context, diagnoses and procedures have analogous risks: a code/description cannot be stored independently of a clinical record, changing a shared description may require multiple updates, and deleting its last clinical record may remove its only stored description. No description conflicts were observed. Encounter specialty differences require historical interpretation before treating copied information as an anomaly.

Missing foreign keys and the measured orphaned references are referential integrity weaknesses, not automatically normalization violations. Final normalization conclusions will be reviewed separately.

### Execution and Scope

All six checks were executed successfully on 2026-12-02 against the existing `healthtech` database in `healthtech_de04`, using the established PowerShell/psql command with `ON_ERROR_STOP=1`. Check 1 reproduced its original 3 / 3 / 0 / 0 results. Results contain aggregate statistics only; all applicable category totals and the specialty percentage reconcile.

No source records, database structures, supplied setup scripts or existing Check 1 content were modified. No source CSV files or environment credentials were read. Work stops at these checks and this preliminary assessment.

