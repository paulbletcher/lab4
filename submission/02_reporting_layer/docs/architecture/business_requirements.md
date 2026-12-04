# HealthTech Analytics — Business Requirements

## 1. Business Context

HealthTech Analytics uses a transactional clinical database to record patient care across a network of hospitals. However, running analytical reports against this database negatively affects clinical operations.

Dr. Efua Mensah, Director of Clinical Informatics, requires a separate reporting layer that provides accurate, timely and understandable reports without modifying the existing clinical database.

## 2. Reporting Requirements

### Report 1 — Monthly Specialty Activity

**Business objective**

Understand the workload of each medical specialty and the number of patients receiving care each month.

**Required metrics**

- Total number of encounters.
- Number of distinct patients.

**Grouping criteria**

- Month.
- Specialty.
- Visit type: outpatient, inpatient and emergency.

**Required source tables**

- encounters
- specialties

**Preliminary calculation rules**

- Count encounters using encounter_id.
- Count distinct patients using patient_id within each reporting group.
- Use admission_date as the proposed reporting date.
- Use encounters.specialty_id as the working source for specialty attribution. See Section 6.1.

**Questions and limitations**

- Investigate missing, invalid and unmatched encounter specialty references.
- Retain unresolved specialty values as unknown or unattributed rather than substituting the provider's current specialty.
- Determine how missing patient identifiers and inconsistent visit types should be handled.
- Distinct patient counts cannot simply be summed across reporting groups.

### Report 2 — Diagnosis and Procedure Combinations

**Business objective**

Identify common combinations of medical conditions and procedures across the hospital network to support resource planning and clinical activity analysis.

**Required metrics**

- Number of distinct encounters containing each diagnosis-procedure combination.

**Required source tables**

- encounters
- diagnoses
- procedures

**Preliminary calculation rules**

- Associate diagnoses and procedures through encounter_id.
- Identify diagnoses using ICD-10 codes.
- Identify procedures using CPT codes.
- Count each encounter once per diagnosis-procedure combination.

**Questions and limitations**

- Investigate inconsistent and missing medical codes.
- Determine how repeated codes within an encounter should be handled.
- Validate encounter references.
- Multiple diagnoses and procedures can cause join fan-out and inflate unrelated metrics.
- Co-occurrence does not establish that a particular procedure was performed to treat a particular diagnosis.

### Report 3 — Readmission Rates by Specialty

**Business objective**

Identify specialties with high readmission rates to support clinical performance assessment and preparation for upcoming readmission penalties.

**Required metrics**

- Total eligible discharges.
- Number of eligible discharges followed by a readmission.
- Readmission rate as a percentage.

**Required source tables**

- encounters
- specialties

**Preliminary calculation rules**

- Identify subsequent encounters belonging to the same patient.
- Apply the 30-day period following discharge specified in the lab brief.
- Count each eligible discharge once, even if multiple subsequent encounters occur within the period.
- Attribute each qualifying readmission outcome to the specialty recorded on the original discharge encounter, using encounters.specialty_id as the working assumption. See Section 6.1.

Readmission rate = (Discharges followed by readmission / Total eligible discharges) × 100

**Questions and limitations**

- Determine whether only inpatient encounters should be eligible.
- Determine how planned readmissions and routine follow-up visits should be treated.
- Investigate how hospital transfers should be handled.
- Establish how same-day returns should be classified.
- Investigate missing discharge dates and invalid encounter dates.
- Account for discharges without a complete 30-day observation window.
- Readmission attribution does not establish that a specialty caused the readmission.
- The supplied definition may not represent the formal criteria used to calculate financial penalties.

### Report 4 — Monthly Revenue by Specialty

**Business objective**

Understand the financial contribution of each specialty to support budgeting, financial planning and resource allocation.

**Required metrics**

- Total billed charges.
- Total recorded payments.

**Grouping criteria**

- Month.
- Specialty.

**Required source tables**

- billing
- encounters
- specialties

**Preliminary calculation rules**

- Associate billing records with encounters through encounter_id.
- Attribute each billing record to the specialty recorded on its associated encounter, using encounters.specialty_id as the working assumption. See Section 6.1.
- Use billed_at as the proposed reporting date.
- Report total charges and recorded payments separately.
- Retain billing records with missing or unmatched specialty references as unknown or unattributed.

**Questions and limitations**

- Define and document a defensible reporting interpretation of revenue using the available billing fields. Distinguish billed charges from recorded payments.
- Investigate missing billing records and invalid encounter references.
- Investigate multiple billing records associated with individual encounters.
- Examine negative amounts, missing amounts and inconsistent payment statuses.
- Prevent duplication of financial amounts during joins.
- The source does not contain payment dates, so actual monthly cash receipts cannot be reliably determined.
- The difference between charges and payments does not necessarily represent outstanding debt.

## 3. General System Requirements

- Retain PostgreSQL as the database technology.
- Implement the reporting layer in a separate schema or database.
- Preserve the original clinical schema and source data.
- Provide reports quickly enough for leadership meetings.
- Support increasing data volumes.
- Implement a reliable and documented refresh process.
- Track provider department history from the introduction of the reporting layer.
- Determine how much historical provider department information can be recovered from existing evidence.
- Produce a reporting solution that other engineers can understand and maintain.
- Protect clinical information and database credentials.

## 4. Performance Requirements

The four reports must be measured against both the existing clinical schema and the proposed reporting layer.

Performance testing must be conducted at:

- The scaling script's default scale factor.
- Three times the default scale factor.

Measurements must include the median of multiple warm runs and one cold run.

The lab brief requires reporting queries to respond quickly enough for leadership meetings but does not specify an exact numerical latency threshold. Any numerical target must be supported by the assessment materials rather than invented.

## 5. Initial Observations

The encounters table is central to all four reporting requirements. It connects patient activity, specialties, diagnoses, procedures and billing information.

The reporting layer must preserve these relationships while preventing duplicate counting and misleading aggregations.

Provider department history is a mandatory requirement that must be considered during the reporting architecture design.

## 6. Status of Business Rules

The calculation rules documented above began as preliminary proposals based on the lab brief and supplied source schema.

They have since been evaluated against the source database, baseline reporting queries and Phase 2 data-quality investigation.

The findings are documented in:

- `docs/diagnosis/data_quality_findings.md`
- `docs/architecture/provider_history_recoverability.md`

For Phase 3, working assumptions will be adopted where necessary to make defensible engineering decisions using the available evidence.

These assumptions represent decisions made for this project. They must not be presented as confirmed HealthTech policies or externally approved business rules.

Each important assumption must document its rationale, supporting evidence, limitations and implications for reporting results.

The original clinical database and source data must remain unchanged.

### 6.1 Proposed Rule — Encounter-Level Specialty Attribution

**Status:** Working assumption adopted for this project; not independently validated against HealthTech's internal attribution policy.

**Proposed business rule**

For reports requiring specialty attribution, use `encounters.specialty_id` as the primary source of specialty information.

This applies to:

- **Monthly Specialty Activity:** Attribute each encounter to its recorded encounter specialty.
- **Readmission Rates:** Attribute each qualifying readmission outcome to the specialty recorded on the original discharge encounter.
- **Monthly Specialty Revenue:** Attribute billing records to the specialty recorded on their associated encounters.

The Diagnosis and Procedure Combinations report remains network-wide and is not affected by this decision.

**Evidence and reasoning**

The Phase 2 data-quality investigation identified 1,397 of 138,448 comparable encounters (1.01%), involving 314 providers, where the encounter specialty differs from the provider's current specialty.

The provider table stores the provider's current specialty rather than a complete historical record of specialty assignments.

Using the specialty recorded directly against an encounter is therefore the more appropriate provisional approach for historical event attribution.

However, the disagreement does not establish that every encounter-level specialty is correct.

**Implications**

- Preserve the specialty recorded against each encounter.
- Do not replace historical encounter specialties with providers' current specialties.
- Do not infer missing historical specialties from current provider information.
- Retain missing or unmatched specialty references as unknown or unattributed rather than silently excluding them.
- Apply this rule consistently across the applicable reporting queries and reporting model.
- Disclose the assumption and its limitations when presenting the reporting results.

**Limitations**

The source data does not independently establish that encounter specialty represents HealthTech's officially approved operational and financial attribution policy.

Consequently, this approach is a documented engineering assumption adopted for this project, not a verified client policy.

The assumption must be considered when interpreting historical specialty activity, readmission rates and revenue results.

### 6.2 Proposed Rule — Verified Patient Identity for Patient-Level Reporting

**Status:** Working assumption adopted for this project; not independently validated against HealthTech's internal patient identity policy.

**Proposed business rule**

Only patient identifiers that successfully match a record in the `patients` table will be treated as verified patient identities for patient-level reporting calculations.

Encounters with missing or unmatched patient references will remain available for reporting activities that do not require verified patient identity.

This applies to:

- **Monthly Specialty Activity:** Include all eligible encounters in encounter counts. Count distinct patients only when their patient IDs match records in the patients table.
- **Readmission Rates:** Include only encounters associated with verified patients when identifying subsequent encounters and calculating readmission rates.
- **Diagnosis and Procedure Combinations:** Do not exclude encounters solely because their patient references are missing or unmatched.
- **Monthly Revenue:** Do not exclude billing records solely because their associated encounters have missing or unmatched patient references.

**Evidence and reasoning**

The Phase 2 data-quality investigation identified:

- 138,688 total encounters.
- 138,593 encounters with valid patient references.
- 95 encounters with non-NULL patient IDs that do not exist in the patients table.
- 92 distinct orphaned patient IDs.
- Zero encounters with NULL patient IDs.

The 95 orphaned encounter references represent 92 distinct unresolved identifiers. The available evidence does not establish the real-world identities represented by these identifiers.

Counting unresolved identifiers as verified patients could produce misleading patient counts and readmission results.

**Implications**

- Preserve all encounter records, including those with unresolved patient references.
- Count distinct patients only when a valid relationship to the patients table exists.
- Exclude encounters with unresolved patient references from patient-level readmission calculations.
- Do not create artificial patient identities or assume that different orphaned identifiers represent different verified individuals.
- Retain unresolved patient references for data-quality monitoring and investigation.
- Report unresolved patient references separately where relevant.

**Limitations**

This approach may result in patient counts that are lower than the actual number of individuals represented in the source data because some patient identities cannot be verified.

The original monthly specialty activity query currently counts distinct non-NULL patient IDs without validating their existence in the patients table. Consequently, its baseline patient counts may differ from reporting results produced under this rule.

The original readmission query already excludes orphaned patient references through an INNER JOIN to the patients table.

This is a documented engineering assumption adopted for the project. It does not establish that HealthTech has formally approved this patient identity policy.

### 6.3 Proposed Rule — Thirty-Day Readmission Calculation

**Status:** Working assumptions adopted for this project; not independently validated against HealthTech's formal clinical readmission policy.

**Proposed business rule**

A readmission occurs when a verified patient has a subsequent encounter with an admission date strictly after a previous encounter's discharge date and on or before 30 days after that discharge.

The calculation will use the following rules:

**Eligibility**

- All three visit types (outpatient, inpatient and emergency) are eligible for the primary project calculation.
- The original discharge encounter must have a valid patient reference matching a record in the patients table.
- The original encounter must have non-NULL admission and discharge dates.
- The discharge date must be greater than or equal to the admission date. Reversed date intervals are excluded, while same-day admission and discharge dates are permitted.
- Encounters with insufficient follow-up are excluded from both the numerator and denominator.

**Readmission identification**

- A subsequent encounter must belong to the same verified patient.
- The subsequent encounter must have a different encounter ID.
- Its admission date must be strictly after the original discharge date.
- The 30-day window is inclusive of day 30.
- Same-day returns are excluded because the source contains date-only values and cannot reliably establish the sequence of events within the same day.
- Subsequent encounters of any visit type may qualify as returns. No additional return encounter discharge, disposition, specialty or visit-type restriction is applied.
- Each eligible discharge is evaluated independently.
- A discharge is counted only once in the numerator, even if multiple qualifying subsequent encounters exist.
- A single return encounter may qualify multiple earlier discharges when their 30-day observation windows overlap.
- A qualifying return encounter may itself become an eligible index discharge if it independently satisfies the eligibility requirements.

**Planned readmissions, transfers and dispositions**

- Records labelled `planned_readmission` remain included in the primary calculation because the available data does not establish a sufficiently reliable method for identifying and excluding all planned return events.
- Records labelled `transferred` remain included because the available source does not establish reliable linkage between transfer episodes.
- Records labelled `expired` are retained in the primary calculation because the available disposition information has not been sufficiently validated to support an exclusion rule.
- These classifications are retained as recorded and are not treated as proof of clinically confirmed readmission circumstances.

**Specialty attribution**

- Attribute each qualifying readmission outcome to the specialty recorded on the original discharge encounter.
- Use `encounters.specialty_id` as the working source for specialty attribution, consistent with Section 6.1.
- Do not substitute the return encounter's specialty or the provider's current specialty for the original discharge specialty.
- Missing or unmatched specialty references remain unknown or unattributed.

**Observation window**

- Use the maximum admission date across the encounters dataset as the provisional observation endpoint.
- A discharge is eligible only when its discharge date is at least 30 days before that endpoint.
- Discharges without a complete 30-day observation period are excluded from both numerator and denominator, even if a qualifying return is already visible.
- The observation endpoint is provisional because the latest recorded admission date does not independently establish that the source dataset contains all subsequent clinical activity.

**Calculation**

Readmission rate = (Eligible discharges followed by at least one qualifying readmission / Total eligible discharges) × 100

The calculation is performed separately for each original discharge specialty. The network-wide rate is calculated using the total numerator divided by the total denominator, rather than taking an unweighted average of specialty percentages.

**Evidence and baseline results**

The Phase 2 investigation established the following baseline:

| Measure                                         |   Count |
| ----------------------------------------------- | ------: |
| Total encounters                                | 138,688 |
| Orphaned patient references                     |      95 |
| Missing discharge dates                         |     565 |
| Reversed date intervals                         |     180 |
| Insufficient follow-up (first exclusion reason) |   5,599 |
| Total excluded encounters                       |   6,439 |
| Eligible discharges                             | 132,249 |
| Eligible discharges followed by readmission     |  32,471 |

The resulting network-wide baseline readmission rate is 24.55%.

The 5,599 insufficient-follow-up exclusions represent the priority exclusion count after earlier exclusions, not necessarily every row independently failing the follow-up condition.

**Limitations**

The calculation is an encounter-based 30-day readmission measure developed for this project. It must not be presented as a validated regulatory readmission or hospital penalty rate.

Important limitations include:

- All visit types are included rather than applying an inpatient-only clinical definition.
- Planned readmissions cannot be reliably distinguished from unplanned returns.
- Hospital transfers cannot be reliably linked and excluded.
- Same-day event sequencing cannot be established using date-only values.
- One return encounter may qualify multiple overlapping discharge windows.
- The observation endpoint does not independently prove complete source-data coverage.
- Duplicate encounters and incomplete patient identity information may affect the accuracy of the results.

These limitations must be disclosed when interpreting readmission rates and comparing specialty performance.

### 6.4 Proposed Rule — Financial Reporting and Billing Amounts

**Status:** Working assumptions adopted for this project; based on the available billing fields and Phase 2 data-quality investigation.

**Proposed business rule**

The monthly specialty revenue report will present billed charges and recorded payments as separate financial measures.

The reporting date will be `billing.billed_at`. Specialty attribution will use the specialty recorded on the encounter associated with each billing record, consistent with Section 6.1.

The following rules will apply:

- **Billed charges:** Sum the recorded `charge_amount` values for billing records associated with each reporting month and specialty.
- **Recorded payments:** Sum the recorded `paid_amount` values for those billing records.
- **Reporting date:** Use `billed_at` for both measures. Monthly payment figures therefore represent recorded payments associated with bills issued during that month, not necessarily cash received during that month.
- **Specialty attribution:** Use the specialty recorded on the associated encounter.
- **Unmatched encounters:** Retain billing records without valid encounter relationships in an unknown or unattributed specialty group rather than silently excluding them.
- **Multiple billing records:** Count each billing record once. Multiple billing records associated with one encounter must remain separate financial records.
- **Negative charges:** Preserve negative charge amounts as recorded and flag them for investigation. Do not automatically convert them to positive values or treat them as confirmed adjustments.
- **Payments exceeding charges:** Preserve recorded payment amounts even when they exceed the associated charge amount. Do not cap payments at charge amounts.
- **Partial payments:** Include the actual recorded payment amount, regardless of whether the payment status is labelled paid, pending or otherwise.
- **Payment status:** Retain payment status as descriptive information, but do not use it as the sole authority for calculating recorded payment amounts.
- **Missing financial amounts:** Do not automatically replace missing charge or payment amounts with zero. Preserve their unknown status and make missing amounts visible through data-quality reporting.

**Evidence and reasoning**

The Phase 2 data-quality investigation identified the following billing issues:

- 141 billing records contain negative charge amounts.
- 577 billing records contain payments exceeding their associated charges.
- 36,256 records labelled as paid have recorded payments below their positive charge amounts.
- 311 billing records have encounter references that do not match existing encounter records.
- The unmatched billing records contain 636,177.56 in recorded charges.

These findings demonstrate that billing amounts and payment-status labels cannot automatically be treated as fully reconciled financial information.

The source billing table contains `charge_amount`, `paid_amount`, `billed_at`, `payment_status` and `payer_type`. It does not contain a separate payment date or adjustment amount.

**Financial interpretation and limitations**

The report will describe billed charges and recorded payments rather than claiming to calculate fully recognized accounting revenue or actual monthly cash receipts.

Because the source does not contain payment dates, recorded payments can only be associated with the billing records and their billing dates. The actual month in which payments were received cannot be established.

Similarly:

- Negative charges may represent credits, reversals or other adjustments, but their exact meaning cannot be established from the available fields.
- Payments exceeding charges cannot automatically be classified as errors or refunds.
- The difference between charges and recorded payments must not automatically be presented as outstanding debt.
- Payment-status labels do not independently establish that an account has been fully settled.
- Billing records without valid encounter relationships cannot be reliably attributed to a specialty.

**Reporting implications**

- Keep billed charges and recorded payments as separate measures.
- Preserve the original financial values rather than making unsupported corrections.
- Ensure each billing record contributes to financial totals only once.
- Keep unmatched billing records visible in an unknown or unattributed specialty group.
- Disclose the limitations of the source financial information when presenting the results.

This is a documented engineering and reporting assumption adopted for the project. It does not establish that the reported amounts represent HealthTech's formally recognized accounting revenue.

### 6.5 — Diagnosis and Procedure Reporting Rules

**Decision:** Include primary and secondary diagnoses and all recorded procedures when calculating network-wide diagnosis-procedure combinations.

The reporting layer will associate diagnoses and procedures using their shared encounter ID. Each distinct diagnosis-procedure code pair will contribute only once per encounter, even if the same code is recorded multiple times.

The following rules will apply:

1. Both primary and secondary diagnoses will be included.
2. All recorded procedures will be considered.
3. Each distinct diagnosis will be paired with each distinct procedure recorded in the same valid encounter.
4. Repeated diagnosis or procedure codes within an encounter will not inflate combination counts.
5. Records with missing diagnosis or procedure codes will be excluded from the combination metric but retained for data-quality monitoring.
6. Records referencing nonexistent encounters will be excluded from the combination metric.
7. Original clinical codes will be preserved. Any code-format normalization will use a separate comparison value and only transformations confirmed to be safe.
8. Code validity will not be assumed without an authoritative reference.

**Counting rule:** The final metric will count the number of distinct encounters in which each diagnosis-procedure combination occurs.

**Double-counting prevention:** Diagnosis-procedure reporting will be kept separate from billing measurements. This prevents multiple diagnoses, procedures or billing records from multiplying encounter counts or revenue.

**Limitation:** A diagnosis-procedure combination indicates that both were recorded during the same encounter. It does not establish that the procedure directly treated the diagnosis.

**Reason for decision:** This approach preserves the available clinical information, supports the business reporting requirement and provides a consistent method of counting combinations without artificially inflating results.

## 7. Reference Materials

- [Architecture overview](architecture_overview.md): accepted reporting architecture and data flow.
- [ADR-001: Use a Separate Reporting Database](../../../03_decision_notes/docs/adrs/ADR-001-reporting-database.md): architecture decision and rationale.
- HealthTech Analytics — DE04 Lab Brief.
- DE04 Data Modeling and Storage Learning Path.
- Supplied schema.sql.
- DE04 Project Roadmap.
