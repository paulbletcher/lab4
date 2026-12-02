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

**Questions and limitations**

- Determine whether the specialty recorded in encounters is reliable.
- Investigate discrepancies between encounter and provider specialties.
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
- Attribute the readmission to the specialty responsible for the original discharge.

Readmission rate = (Discharges followed by readmission / Total eligible discharges) × 100

**Questions and limitations**

- Determine whether only inpatient discharges should be eligible.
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
- Identify specialties through the associated encounters.
- Use billed_at as the proposed reporting date.
- Report total charges and recorded payments separately.

**Questions and limitations**

- Confirm the appropriate business definition of revenue.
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

The exact numerical latency target remains to be confirmed.

## 5. Initial Observations

The encounters table is central to all four reporting requirements. It connects patient activity, specialties, diagnoses, procedures and billing information.

The reporting layer must preserve these relationships while preventing duplicate counting and misleading aggregations.

Provider department history is a mandatory requirement that must be considered during the reporting architecture design.

## 6. Status of Business Rules

The calculation rules documented above are preliminary proposals based on the lab brief and supplied source schema.

They will be evaluated during source analysis, data quality investigation and baseline query development.

No data quality problems have been confirmed through SQL analysis during this task. No changes have been made to the clinical database.

## 7. Reference Materials

- HealthTech Analytics — DE04 Lab Brief.
- DE04 Data Modeling and Storage Learning Path.
- Supplied schema.sql.
- DE04 Project Roadmap.
