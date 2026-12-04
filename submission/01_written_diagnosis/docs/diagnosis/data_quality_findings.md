# DE04 Phase 2 Data Quality and Integrity Findings

Investigation completed on 2026-12-02 against **healthtech.clinical only**, PostgreSQL 16.15 in healthtech_de04. No scaled database was queried for these source-quality conclusions.

## Scope, method and evidence

The consolidated [SQL investigation](../../sql/03_data_quality/01_data_quality_investigation.sql) executes one target-guarded **REPEATABLE READ READ ONLY** transaction. Its 29 aggregate evidence sections cover outstanding relationships, all 50 columns, candidate duplication, categories/codes, dates, billing, coverage, history and report impact. It creates no database objects, changes no settings and exports no patient identifiers, names, DOBs or individual financial records.

- [Final execution evidence](../../results/data_quality/investigation.json): successful exit, no SQL errors, 29 completed sections.
- [Validation and preservation evidence](../../results/data_quality/validation.json): 22 passing assertions; 132 protected files unchanged; source table digests match within the transaction and in an independent post-transaction read-only check.
- [Existing relationship findings](../architecture/relationship_validation.md) and [normalization findings](../architecture/normalization_assessment.md) are reused. New relationship SQL covers only the four outstanding edges.
- [Provider history assessment](../architecture/provider_history_recoverability.md) gives recoverability/confidence by period.

The existing container was stopped at inspection and was started without recreation, volume changes or resource changes. The initial 24-section run succeeded; temporal/coverage overlaps, billing candidate amounts and readmission context were added before the final 29-section run. The final evidence matches the final SQL hash. The client deadline was 300 seconds; no execution timed out or failed. Aggregate evidence output is not a performance benchmark.

The README roadmap and project business requirements were reviewed. A standalone DE04 lab brief was not located; alignment with unavailable original programme material remains a documentation limitation.

## Classification and interpretation

**Confirmed data problem** means a measured referential or internal-consistency defect. **Potential anomaly** means the records require business interpretation. **Expected/system limitation** means absent information or a condition not necessarily erroneous. Risks are review priorities: High for identity, financial or historical-attribution exposure; Medium for classification/coverage ambiguity; Low for limited observed impact. No Critical finding is established by this evidence.

All financial amounts below are in source currency units; the schema does not record a currency. Candidate duplicate rows are not confirmed duplicate transactions or people. Percentages identify their denominators. Finding populations overlap and must not be added together. Comparison-only trimming/case/punctuation changes never update source values.

## F01 - Unenforced and incomplete relationships

**Classification:** Confirmed referential problems; department NULLs require historical interpretation. **Risk:** High.

**Detection:** DQ01_remaining_relationships partitions each child into valid, NULL and orphaned references; earlier six relationships are reused.

**Evidence:** The four outstanding relationships are below. Providers have valid specialties/departments and all procedure providers exist. Encounters have 57,434 NULL department references (41.41%); the remaining 81,254 departments exist. Existing source findings remain 95 orphan patient references, 240 orphan encounter-provider references and 311 orphan billing-encounter references. No foreign keys are declared; there are eight original primary-key indexes.

**Business impact:** Missing parents prevent reliable identity/attribution. A NULL department is not itself an orphan or evidence of incorrect entry.

**Reporting impact:** Patient orphans affect distinct-patient interpretation/readmissions; billing orphans affect specialty revenue attribution. Department gaps affect department-level historical analysis.

| Relationship | Total | Valid | NULL | Orphan |
| --- | --- | --- | --- | --- |
| providers.specialty_id -> specialties.specialty_id | 318 | 318 | 0 | 0 |
| providers.department_id -> departments.department_id | 318 | 318 | 0 | 0 |
| procedures.provider_id -> providers.provider_id | 126,377 | 126,377 | 0 | 0 |
| encounters.department_id -> departments.department_id | 138,688 | 81,254 | 57,434 | 0 |

## F02 - Missing values and padded names

**Classification:** Measured missingness and formatting; not all missingness is erroneous. **Risk:** Medium.

**Detection:** DQ02_missing_values profiles all 50 columns. NULL, empty text and whitespace-only text are separate categories; padded nonblank text is a further flag.

**Evidence:** Only three columns contain NULLs: patients.sex 3,372/40,520 (8.32%); encounters.discharge_date 565/138,688 (0.41%); encounters.department_id 57,434/138,688 (41.41%). There are 277 padded nonblank patient last names (0.68%). No empty or whitespace-only text occurs. All other columns have zero NULLs; no other padded nonblank text was found.

**Business impact:** Unknown sex may be legitimate. Missing discharge may mean an open encounter. Name padding can fragment identity comparisons; no patient names are exported.

**Reporting impact:** NULL discharge excludes records from current readmission eligibility. Sex variation does not directly change the four baseline queries, but matters to future demographic reporting.

| Table.column | Total | NULL | Empty | Whitespace only | Padded nonblank |
| --- | --- | --- | --- | --- | --- |
| patients.sex | 40,520 | 3,372 | 0 | 0 | 0 |
| patients.last_name | 40,520 | 0 | 0 | 0 | 277 |
| encounters.discharge_date | 138,688 | 565 | 0 | 0 | 0 |
| encounters.department_id | 138,688 | 57,434 | 0 | 0 | 0 |

## F03 - Duplicate business-key candidates

**Classification:** Potential anomalies, not confirmed duplicate entities or transactions. **Risk:** High.

**Detection:** DQ03_duplicate_candidates groups complete exact business keys, exports only group/row/excess counts, and reports incomplete-key exclusions. Patient core uses first/last name, DOB and sex; location adds city/region. DQ10_patient_comparison_candidates compares case-folded values and trimmed first/last names with the same complete location key.

**Evidence:** Candidate populations are shown below. No NPI or procedure-key duplicates were found. Comparison-only case/edge-whitespace handling increases location-demographic matches from 111 groups/222 rows to 392 groups/784 rows (1.93% of patients). All 3,372 patients with missing sex are excluded from these complete-key comparisons; this does not establish that they are unique.

**Business impact:** People can share demographics; encounters and clinical actions can repeat legitimately. No identity resolution, deduplication or record deletion is justified solely by these matches.

**Reporting impact:** Potential duplicate patients split longitudinal histories; potential duplicate encounters inflate activity/readmission denominators; repeated diagnoses can multiply joins; repeated billing may inflate financial totals.

| Candidate key | Total | Incomplete key excluded | Groups | Rows in groups | Excess beyond one/group |
| --- | --- | --- | --- | --- | --- |
| providers_npi | 318 | 0 | 0 | 0 | 0 |
| patients_core_demographics | 40,520 | 3,372 | 115 | 230 | 115 |
| patients_demographics_location | 40,520 | 3,372 | 111 | 222 | 111 |
| encounters_business_key | 138,688 | 565 | 261 | 522 | 261 |
| diagnoses_business_key | 255,612 | 0 | 2,100 | 4,200 | 2,100 |
| procedures_business_key | 126,377 | 0 | 0 | 0 | 0 |
| billing_business_key | 136,612 | 0 | 420 | 840 | 420 |

Billing candidate rows carry 1,745,641.20 charges and 1,193,568.44 payments. **Only if** one row per group were ultimately confirmed correct would the hypothetical excess be 872,820.60 charges and 596,784.22 payments. These are not established overbilling/losses. Billing keys include encounter, date, charge, payment and payer, but exclude payment status; diagnosis keys exclude primary flag/description. Incomplete-key rows and differences in omitted fields limit conclusions.

## F04 - Inconsistent categorical representations

**Classification:** Confirmed representation differences; semantic mappings unverified. **Risk:** Medium.

**Detection:** DQ04_categories reports exact frequencies plus case/edge-whitespace comparison values. No arbitrary spelling dictionary or sex-code mapping is imposed.

**Evidence:** Sex has nine non-NULL raw values: M 6,557; m 3,467; F 6,713; f 3,511; Male 3,354; Female 3,431; 1 3,375; 2 3,337; U 3,403. NULL sex is counted in F02. The M/m and F/f families contain 20,248 records (49.97%). The meaning of numeric codes 1/2 and U requires a source codebook.

**Business impact:** Equivalent representations can fragment demographic groups. Numeric codes must not be assigned meanings from guesswork.

**Reporting impact:** The four baseline queries do not group by sex. Encounter visit/source/disposition and billing payer/status have no multiple raw values collapsing under case/edge-whitespace comparison; that does not prove spelling or semantic correctness. NHIS being uppercase alone is not an inconsistency.

| Field | Non-NULL raw categories | Comparison categories | Comparison families with variants |
| --- | --- | --- | --- |
| billing.payer_type | 4 | 4 | 0 |
| billing.payment_status | 4 | 4 | 0 |
| departments.department_name | 12 | 12 | 0 |
| encounters.admission_source | 5 | 5 | 0 |
| encounters.discharge_disposition | 6 | 6 | 0 |
| encounters.visit_type | 3 | 3 | 0 |
| patients.region | 10 | 10 | 0 |
| patients.sex | 9 | 7 | 2 |
| providers.active | 2 | 2 | 0 |
| specialties.specialty_name | 12 | 12 | 0 |

## F05 - Diagnosis code-format families

**Classification:** Confirmed format variation; clinical equivalence remains provisional. **Risk:** Medium.

**Detection:** DQ04_code_variants groups by uppercase alphanumeric comparison values; punctuation is ignored only for investigation. Earlier exact-description checks are reused.

**Evidence:** 17 diagnosis families have multiple raw formats, covering 217,455/255,612 diagnosis records (85.07%). These include C50.911/C50911 and B50.9/B509. Thirty-seven raw diagnosis codes produce twenty comparison families. CPT codes remain fifteen raw/fifteen comparison families with no variants.

**Business impact:** Counts cover all records in mixed-format families, not the number of proven invalid codes. Codebook/version review is needed before treating variants as equivalent. Existing exact-code descriptions remain internally consistent.

**Reporting impact:** Original diagnosis/procedure reporting separates raw codes, potentially fragmenting frequencies across formatting variants. No reporting query or code was changed.

| Comparison code | Raw formats | Records in family |
| --- | --- | --- |
| B509 | B50.9, B509 | 12,776 |
| C50911 | C50.911, C50911 | 13,498 |
| D571 | D57.1, D571 | 12,709 |
| E119 | E11.9, E119 | 12,741 |
| E785 | E78.5, E785 | 12,725 |
| F329 | F32.9, F329 | 12,766 |
| I509 | I50.9, I509 | 12,844 |
| I639 | I63.9, I639 | 12,748 |
| J189 | J18.9, J189 | 12,757 |
| J449 | J44.9, J449 | 12,709 |
| J45909 | J45.909, J45909 | 12,693 |
| K3580 | K35.80, K3580 | 12,555 |
| N183 | N18.3, N183 | 12,825 |
| N390 | N39.0, N390 | 12,767 |
| R079 | R07.9, R079 | 12,860 |
| S72001A | S72.001A, S72001A | 12,776 |
| Z3800 | Z38.00, Z3800 | 12,706 |

## F06 - Chronological inconsistencies and observed boundaries

**Classification:** Confirmed internal chronology conflicts; field corrections unresolved. **Risk:** High.

**Detection:** DQ05_date_boundaries establishes the extract window; DQ05_date_integrity compares recorded dates only where comparable. No today-based validity test is used.

**Evidence:** Admissions run 2024-09-01 through 2026-08-31. Billing and diagnosis dates share those bounds; procedure dates extend to 2026-09-21 and recorded discharges start 2024-08-31. There are 180 reversed encounter intervals (0.13% of 138,123 complete intervals), 1,645 registrations before DOB (4.06% of patients), and 139 encounters before the matched patient DOB (0.10% of 138,593 matched encounters). No DOB values are saved.

**Business impact:** These contradictions make chronology/identity interpretation unreliable; the evidence cannot choose which field is wrong. A procedure beyond the admission-window endpoint is not automatically future/invalid.

**Reporting impact:** Readmission eligibility excludes reversed/missing intervals; age/registration-based reporting would be unreliable for flagged populations. Activity/revenue still retain those records according to original queries.

| Chronology rule | Joined records | Comparable | Flagged | Flagged/comparable |
| --- | --- | --- | --- | --- |
| registration_before_birth | 40,520 | 40,520 | 1,645 | 4.06% |
| discharge_before_admission | 138,688 | 138,123 | 180 | 0.13% |
| procedure_before_provider_hire | 126,377 | 126,377 | 0 | 0.00% |
| encounter_before_provider_hire | 138,448 | 138,448 | 0 | 0.00% |
| encounter_before_registration | 138,593 | 138,593 | 0 | 0.00% |
| encounter_before_birth | 138,593 | 138,593 | 139 | 0.10% |
| procedure_after_discharge | 126,377 | 125,864 | 159 | 0.13% |
| diagnosis_after_discharge | 255,612 | 254,528 | 314 | 0.12% |
| billing_before_admission | 136,301 | 136,301 | 0 | 0.00% |
| diagnosis_before_admission | 255,612 | 255,612 | 0 | 0.00% |
| procedure_before_admission | 126,377 | 126,377 | 0 | 0.00% |

No billing-before-admission, procedure-before-admission, diagnosis-before-admission, encounter-before-registration or provider-hire chronology flags were found under these comparisons. All required comparison dates except discharge are recorded. Provider hire dates range from 2013-09-25 to 2024-07-29; all precede the admission window.

## F07 - Child date flags overlap reversed parent intervals

**Classification:** Potential child-date anomalies explained by an already-flagged parent interval. **Risk:** Medium.

**Detection:** DQ10_temporal_overlap separates after-discharge flags on reversed versus nonreversed encounters.

**Evidence:** All 314 diagnosis-after-discharge rows (174 encounters) and all 159 procedure-after-discharge rows (107 encounters) occur on reversed encounter intervals. Both counts are zero on nonreversed intervals.

**Business impact:** The source evidence does not establish that the diagnosis/procedure date is independently wrong; the discharge interval already contradicts admission.

**Reporting impact:** Do not add 314 and 159 to the 180 reversed encounters as independent bad encounters. Units differ and populations overlap. No clinical date correction was inferred.

## F08 - Readmission exclusions and definition limitations

**Classification:** Measured eligibility exclusions and expected definition limitations. **Risk:** High.

**Detection:** DQ05_readmission_exclusions applies a priority waterfall matching the original query; DQ10_readmission_context profiles eligible dispositions without redefining the metric.

**Evidence:** 132,249/138,688 encounters are eligible (95.36%). Exactly 6,439 are excluded: 95 orphan patients, 565 missing discharges, 180 reversed intervals and 5,599 with less than 30 days observable follow-up. This reproduces the prior baseline validation.

**Business impact:** Exclusions combine integrity problems, open encounters and ordinary follow-up censoring; they must not all be described as errors.

**Reporting impact:** Among eligible discharges, planned_readmission=4,759, transferred=7,827 and expired=2,566 are retained by the original definition. Those labels need clinical interpretation. Date-only data cannot reliably identify same-day sequencing; no external-network encounters are present. The previously reported 24.55% source rate is a baseline definition, not a regulatory/clinical certification.

| First exclusion reason | Encounters | Percent of all encounters |
| --- | --- | --- |
| 02_orphan_patient | 95 | 0.07% |
| 04_null_discharge | 565 | 0.41% |
| 05_reversed_dates | 180 | 0.13% |
| 06_insufficient_followup | 5,599 | 4.04% |
| 07_eligible | 132,249 | 95.36% |

## F09 - Negative charges and payments above charges

**Classification:** Potential financial anomalies; credits, refunds and adjustments unresolved. **Risk:** High.

**Detection:** DQ06_billing_flags screens amounts; DQ06_status_amount_matrix partitions amount classes within raw status.

**Evidence:** There are 141 negative charges (0.10%), totaling -297,981.30 charges and 210,341.91 recorded payments. No charges/payments are NULL, no charges are zero and no payments are negative. There are 23,032 zero payments (16.86%). The 577 payment-above-charge flags include all 141 negative-charge rows plus 436 positive-charge rows. Positive-charge overpayment candidates carry 697,917.74 charges and 953,350.32 payments; their arithmetic difference is 255,432.58.

**Business impact:** Negative charges may be credits/refunds; row-level payment/charge mismatches may reflect allocation or adjustment rules. No adjustment type, refund linkage, currency or payment dates are available. These are not proven fraudulent/incorrect transactions.

**Reporting impact:** The original revenue query correctly preserves recorded signed amounts. The 577-row union carries 399,936.44 net charges and 1,163,692.23 payments. These associated amounts are not established loss or debt. The 141 and 577 populations must not be added.

## F10 - Payment-status labels do not consistently describe recorded balances

**Classification:** Potential status/amount disagreement; lifecycle rules unavailable. **Risk:** High.

**Detection:** DQ06_status_amount_matrix compares each raw status with disjoint amount classes; DQ06_billing_flags screens the paid label without assigning meanings to other statuses.

**Evidence:** Of 54,113 paid-labelled rows, 36,256 have positive charges and payment below charge (67.00%): 27,209 positive partial payments and 9,047 zero payments. Those rows carry 69,801,750.32 charges and 37,553,312.10 payments. Outstanding includes 9,004 rows with equal positive amounts; partially_paid includes 8,910 equal-positive rows and 362 positive-charge overpayment candidates. Across all statuses, 68,423 rows have positive partial payments (50.09%).

**Business impact:** Partial payments are legitimate possibilities. A paid label may have a system-specific meaning or stale lifecycle state. Written-off rows can retain payment history; they cannot be labelled erroneous from status alone. No approved status lifecycle is available.

**Reporting impact:** Revenue totals measure recorded amounts; status alone is unsafe for deriving settled debt, write-off amounts or cash receipts. The charge-payment difference is not proven receivables.

| Status | Amount class | Rows | Charges | Payments |
| --- | --- | --- | --- | --- |
| outstanding | equal_positive_amounts | 9,004 | 17,556,794.46 | 17,556,794.46 |
| outstanding | negative_or_refund_candidate | 22 | -43,713.82 | 34,388.42 |
| outstanding | payment_above_charge | 14 | 17,595.39 | 26,321.34 |
| outstanding | positive_partial_payment | 13,546 | 26,579,544.10 | 19,165,308.38 |
| outstanding | zero_payment_positive_charge | 4,858 | 9,508,399.52 | 0.00 |
| paid | equal_positive_amounts | 17,759 | 34,726,212.55 | 34,726,212.55 |
| paid | negative_or_refund_candidate | 61 | -93,354.41 | 58,160.16 |
| paid | payment_above_charge | 37 | 83,850.79 | 119,077.37 |
| paid | positive_partial_payment | 27,209 | 52,501,394.36 | 37,553,312.10 |
| paid | zero_payment_positive_charge | 9,047 | 17,300,355.96 | 0.00 |
| partially_paid | equal_positive_amounts | 8,910 | 17,121,451.74 | 17,121,451.74 |
| partially_paid | negative_or_refund_candidate | 36 | -86,242.99 | 54,192.27 |
| partially_paid | payment_above_charge | 362 | 542,321.20 | 737,874.91 |
| partially_paid | positive_partial_payment | 14,069 | 27,315,053.00 | 19,484,588.68 |
| partially_paid | zero_payment_positive_charge | 4,570 | 8,923,368.40 | 0.00 |
| written_off | equal_positive_amounts | 8,923 | 17,492,450.53 | 17,492,450.53 |
| written_off | negative_or_refund_candidate | 22 | -74,670.08 | 63,601.06 |
| written_off | payment_above_charge | 23 | 54,150.36 | 70,076.70 |
| written_off | positive_partial_payment | 13,599 | 26,992,758.32 | 19,349,121.98 |
| written_off | zero_payment_positive_charge | 4,541 | 8,856,487.63 | 0.00 |

## F11 - Large positive charges

**Classification:** Exploratory distribution screen, not confirmed billing errors. **Risk:** Medium.

**Detection:** DQ06_amount_distribution calculates quartiles and the 99th percentile on positive charges only, then screens above Q3+3*IQR. This global statistical fence is not a business approval threshold.

**Evidence:** Q1=195.81, Q3=1,815.14 (display rounded to two decimals); the computed fence is 6,673.15. There are 13,679 rows above it (10.01% of all bills), carrying 151,457,496.12 charges. There are 1,365 rows above the computed p99 (16,357.65 displayed rounded). Full numeric outputs remain in JSON.

**Business impact:** Specialty and procedure mix can produce a legitimate heavy tail. No tariff, quantity, service-line detail or approved charge range is present.

**Reporting impact:** Large amounts concentrate financial totals and deserve business review, but no amount was capped, excluded or changed. Outlier populations can overlap duplicate/negative/status findings.

## F12 - Billing attribution fails for orphaned encounters

**Classification:** Confirmed referential problem, extending prior finding. **Risk:** High.

**Detection:** DQ06_billing_attribution uses left joins and disjoint attribution reasons, preserving one row per bill.

**Evidence:** 311/136,612 bills (0.23%) lack an existing encounter, with 636,177.56 charges and 0.00 payments. The remaining 136,301 rows are attributable and carry 264,638,029.45 charges and 183,612,932.65 payments. This reconciles the earlier monthly revenue validation exactly.

**Business impact:** An inner join to encounters would drop the orphaned financial records. The source provides no reliable specialty for them.

**Reporting impact:** Original revenue retains an unattributed group. Missing-attribution charges are 0.24% of source charges; retention preserves amounts but cannot restore attribution.

## F13 - Missing child coverage and multiple primary diagnoses

**Classification:** Measured coverage gaps and potential primary-flag anomalies. **Risk:** Medium.

**Detection:** DQ07_encounter_coverage groups child tables before joining; DQ10_coverage_overlap explicitly partitions overlapping gaps.

**Evidence:** There are 2,806 encounters without diagnoses (2.02%), 54,152 without procedures (39.05%), and 2,806 without bills. The 2,806 without diagnosis and billing are exactly the same all-three-missing group. Another 51,346 lack procedures only; 84,536 have all three child types. Thus coverage-gap union is 54,152, not the sum of absence counts. There are 1,515 encounters with multiple true primary diagnoses (1.09%); no diagnosis flags are NULL, and no encounter with diagnoses lacks a true primary. There are 419 encounters with multiple bills.

**Business impact:** Procedures are not mandatory for every encounter. Multiple bills and primary diagnoses require grain/business-rule review; the source does not enforce one primary diagnosis per encounter. Missing child records may represent incomplete/open activity rather than lost records.

**Reporting impact:** Only encounters with both code types contribute to diagnosis/procedure combinations. Missing billing gives no basis to invent charges. Duplicate diagnoses can overlap multiple-primary findings; that overlap was not quantified, so their counts must not be added.

| Visit type | Encounters | No diagnosis | No procedure | No bill | Multiple primary | Multiple bills |
| --- | --- | --- | --- | --- | --- | --- |
| emergency | 28,542 | 257 | 11,142 | 257 | 312 | 76 |
| inpatient | 29,470 | 270 | 10,954 | 270 | 337 | 100 |
| outpatient | 80,676 | 2,279 | 32,056 | 2,279 | 866 | 243 |

## F14 - Procedure-versus-encounter provider differences reflect unmatched encounter references

**Classification:** Confirmed reference limitation; no valid-provider mismatch demonstrated. **Risk:** Medium.

**Detection:** DQ07_provider_consistency distinguishes numeric differences from comparisons with both providers present.

**Evidence:** 208/126,377 procedures (0.16%) have a different numeric provider ID from their encounter. All procedure provider references are valid, but zero differences have both providers valid. Therefore the 208 differences occur with an unmatched encounter provider, not a demonstrated disagreement between two existing providers. Neither side has NULL provider IDs.

**Business impact:** A performing provider may legitimately differ from an encounter provider in general. These records first require resolution of the existing orphan encounter-provider problem.

**Reporting impact:** Do not create a separate confirmed provider-assignment error population from these 208 rows or add them to the 240 orphan encounter records; the units and populations overlap.

## F15 - Provider department history is only partly observable

**Classification:** Expected system limitation and historical-attribution ambiguity. **Risk:** High.

**Detection:** DQ08 monthly completeness, provider/day/month department counts, source schema comments, database relation/trigger inventory and local repository/snapshot search. No assignment history was reconstructed or written.

**Evidence:** September 2024-June 2025 has 57,434 encounters, all without department IDs. July 2025-August 2026 has 81,254 encounters, all with valid departments; 81,106 also have valid providers and dates. All 318 providers have observations; 289 have one observed department and 29 have multiple. There are 98 multi-department provider-months and 50 multi-department provider-days involving 20 providers/114 observations. There are 3,649 historical encounter/current-provider department differences among 81,106 comparable observations (4.50%).

**Business impact:** The provider table explicitly stores CURRENT department only, with no effective dates. An encounter department records event attribution, not proof of exclusive employment assignment. No user history/audit relation or clinical user trigger exists; no local provider snapshots were found. External HR/audit/backups were not available.

**Reporting impact:** Early department history is unrecoverable from inspected evidence. Later event observations are available, but exact change dates, gaps and exclusive intervals are not established. Current departments must not be assumed correct for all historical events. See the separate recoverability document for confidence levels.

## F16 - Encounter and current-provider specialties disagree

**Classification:** Measured disagreement; correct historical attribution unresolved. **Risk:** High.

**Detection:** Reuse normalization Check 5; DQ09_specialty_difference_financial_impact extends it to financial exposure using pre-aggregated billing.

**Evidence:** 1,397/138,448 comparable encounters differ (1.01%), involving 314 providers. Their 1,373 bills carry 2,821,752.55 charges and 1,947,545.03 payments. These are associated totals, not measured misstatements.

**Business impact:** Current provider specialty may differ from encounter-specific or historical specialty. No authoritative specialty history is present to establish which value is correct.

**Reporting impact:** Activity, readmission and revenue specialty attribution may change if different recorded specialty sources are chosen. The original reports continue to use encounter specialty; no correction or architecture decision was made.

## F17 - Other repeated information and inactive/no-activity entities

**Classification:** Previously measured structural risks and expected extract limitations. **Risk:** Low.

**Detection:** Reuse the six normalization checks and DQ07_parent_activity; no unnecessary repeat hospital/description query.

**Evidence:** Earlier evidence records 33 departments with three hospital ID/name pairs (30 redundant occurrences), no conflicting names; all 37 diagnosis codes and 15 procedure codes have one exact observed description; tested code-list delimiters are absent. There are 14 patients without encounters, zero providers without encounters/procedures and zero departments without encounters. The current provider active field has 12 false and 306 true values.

**Business impact:** Repeated hospital/code descriptions can create maintenance risks under their assumed dependencies. Absence of activity inside an extract, or a current inactive flag alongside historical care, is not itself incorrect.

**Reporting impact:** No immediate numerical discrepancy is established by these checks. No historical inactivity periods, hospital master or authoritative terminology version can be recovered from these fields alone.

## Reporting impact summary

The following associations preserve the original reporting definitions. Financial values identify records linked to findings; they do not prove loss, overbilling or correction amounts.

| Report | Quantified exposure | Interpretation |
| --- | --- | --- |
| Monthly specialty activity | 95 encounters reference 92 nonexistent patient ID values; 522 rows form 261 encounter candidate groups; 1,397 specialty disagreements | Activity counts retain encounters; unmatched IDs can contribute to raw distinct-patient counts. Counts overlap and do not prove how many patients/events should be removed. |
| Diagnosis/procedure combinations | 84,536 encounters have both code types; 237,018 raw joined pairs versus 235,126 distinct encounter/code-pair occurrences; 4,200 rows in 2,100 diagnosis candidate groups | DISTINCT prevents repeated same-code encounter pairs from increasing a group count, but does not correct code-format fragmentation or establish clinical validity. |
| Readmission rates | 132,249 eligible, 6,439 excluded; 180 reversed intervals; 139 encounters precede matched DOB; demographic duplicate candidates | Eligibility matches original validation. Identity splits/merges, dates and planned-return/transfer assumptions can affect interpretation; no alternate rate is invented. |
| Monthly specialty revenue | 311 orphan bills, 636,177.56 charges; 840 billing candidate rows; 577 amount-screen flags; 1,373 bills linked to specialty disagreement | Retain original signed totals and unattributed bucket. Candidate duplicate excess and financial-flag totals are separate overlapping screens, not additive losses. |

## Overlap and denominator discipline

- Five encounter flags (invalid patient, invalid provider, invalid specialty, missing/invalid department, incomplete/reversed dates) form disjoint combinations in DQ09_encounter_issue_overlap. Their union is **58,184 encounters**, including expected historical missing departments. The complement is 80,504. This is not a count of confirmed erroneous encounters.
- Billing amounts in those combinations are attached only after billing is aggregated by encounter. Orphan billing cannot join to an encounter and is reported separately in DQ06.
- All negative-charge rows fall within the payment-above-charge flag. The union is 577, not 718.
- All diagnosis/procedure after-discharge flags overlap reversed parent intervals.
- All missing diagnosis/billing encounters also lack procedures; coverage-gap union is 54,152.
- Exact and comparison-normalized patient candidate sets overlap. Multiple-primary and duplicate-diagnosis overlap was not quantified. Cross-finding duplicate/status/outlier overlap is not fully quantified, so their counts/amounts must not be added.
- Ratios use their stated base population or comparable records. A zero finding proves only that the specified rule detected none.

## Unresolved interpretation and review boundaries

The investigation is complete within the available source, but business resolution is pending: sex-code meanings; medical code equivalence/version; identity and transaction duplicate adjudication; primary-diagnosis grain; payment-status lifecycle, credits/refunds and allocation; historical provider assignment semantics; and the approved clinical readmission definition. No source correction is justified by a candidate flag alone.

The schema has no payment date, quantities/tariffs, time-of-day encounter detail, hospital master, assignment effective dates or external encounter feeds. No external audit/HR/backups were available. Those are evidence limits, not zero measured problems.

No source data, CSV, existing SQL, index, PostgreSQL setting, benchmark result or reporting architecture was modified. No Phase 3 work, staging, commit or push was performed. Review these findings before moving to the next phase.

## Reuse inventory

- sql/01_source_analysis/schema_inspection.sql: existing schema/constraint inventory.
- sql/01_source_analysis/relationship_validation.sql: five earlier relationship checks.
- sql/01_source_analysis/normalization_checks.sql: existing sixth relationship coverage, hospital/code consistency and repeated-specialty checks.
- sql/01_source_analysis/hypothesis_queries.sql: monthly department completeness logic extended by DQ08.
- sql/08_validation/: prior activity, combination, readmission and revenue validation evidence; key totals are reconciled here without rerunning the four original reports.
- scripts/validate_scaled.py and loader validation evidence remain scaling/preparation checks, not source duplicate evidence.

## Evidence section inventory

| Evidence section | Aggregate rows |
| --- | --- |
| DQ00_environment | 1 |
| DQ00_source_before | 8 |
| DQ01_remaining_relationships | 4 |
| DQ02_missing_values | 50 |
| DQ03_duplicate_candidates | 7 |
| DQ04_categories | 68 |
| DQ04_code_variants | 35 |
| DQ05_date_boundaries | 7 |
| DQ05_date_integrity | 11 |
| DQ05_readmission_exclusions | 5 |
| DQ06_billing_flags | 1 |
| DQ06_status_amount_matrix | 20 |
| DQ06_amount_distribution | 1 |
| DQ06_billing_attribution | 2 |
| DQ07_encounter_coverage | 3 |
| DQ07_provider_consistency | 1 |
| DQ07_parent_activity | 4 |
| DQ08_monthly_department_coverage | 24 |
| DQ08_provider_history_summary | 1 |
| DQ08_monthly_history_confidence | 14 |
| DQ09_encounter_issue_overlap | 9 |
| DQ09_activity_and_combination_impact | 1 |
| DQ09_specialty_difference_financial_impact | 1 |
| DQ10_temporal_overlap | 2 |
| DQ10_billing_candidate_amounts | 1 |
| DQ10_patient_comparison_candidates | 1 |
| DQ10_coverage_overlap | 3 |
| DQ10_readmission_context | 6 |
| DQ99_source_after | 8 |

