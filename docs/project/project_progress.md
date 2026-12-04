# Project Progress

**Current status (2026-12-04): Phases 0-9 implemented; Phase 10 deliverables packaged with the explicit assessment gaps in final_quality_review.md.**
Earlier entries below record the status at the time of each activity.

### Phase 2 — Task 1.1: Specialty Activity

Status: Completed

The baseline query returned 864 reporting rows covering
24 months, 12 specialties and three visit types.

Validation confirmed that the report accounted for all
138,688 source encounters, with no difference between
the reported and source encounter totals.

Outpatient encounters were the most common visit type
in the reviewed output.

Distinct patient counts are not additive across reporting
groups because patients may appear in multiple months,
specialties or visit types.

Orphaned patient references may also affect the accuracy
of distinct patient counts. This will be investigated
during the data quality assessment.

Formal performance measurements will be conducted
during Phase 2, Task 2.

### Phase 2 — Task 1.2: Diagnosis and Procedure Combinations

Status: Completed

The baseline query returned 555 distinct diagnosis-procedure
code combinations, representing 235,126 encounter-combination
occurrences.

The most frequent combination was ICD-10 code C50.911
and CPT code 96413, occurring in 1,568 distinct encounters.

Validation using deduplicated diagnosis and procedure records
produced identical results, with zero mismatched combinations.

The total combination count exceeds the source encounter count
because a single encounter can contain multiple diagnoses
and procedures. This is expected behaviour.

Inconsistent ICD-10 code formatting was observed. For example,
C50.911 and C50911 are reported separately despite appearing
to represent the same diagnosis code.

This inconsistency may distort combination frequencies and
rankings. It will be investigated during the data quality
assessment.

The baseline preserves original code formats, excludes NULL
codes and includes both primary and secondary diagnoses.

Co-occurrence does not establish that a procedure was
performed specifically to treat a particular diagnosis.

Formal performance measurements will be conducted during
Phase 2, Task 2.

### Phase 2 — Task 1.3: Readmission Rates

Status: Completed

Of the 138,688 source encounters, 132,249 qualified
for the 30-day readmission calculation.

A total of 32,471 eligible discharges were followed
by at least one qualifying return encounter, resulting
in a network-wide readmission rate of 24.55%.

Oncology recorded the highest readmission rate at
27.37%, followed by General Surgery at 25.36%.
Nephrology recorded the lowest rate at 23.65%.

Validation using EXISTS produced identical results
across all 12 specialties.

A total of 6,439 encounters (4.64%) were excluded
under the defined eligibility rules. The individual
reasons for these exclusions will be investigated
during the data quality assessment.

Reporting assumptions:

- All three visit types are eligible.
- Patient references must exist in the patients table.
- Admission and discharge dates must be valid.
- Returns occurring 1–30 days after discharge qualify.
- Multiple returns count as one readmitted discharge.
- Readmissions are attributed to the original specialty.
- Discharges without 30 days of observable follow-up
  are excluded.
- The latest admission date is used provisionally
  as the observation endpoint.

Limitations:

- Planned visits and transfers may inflate rates.
- Same-day readmissions cannot be reliably identified
  because the source records dates without times.
- Encounters outside the hospital network may not
  be captured.
- The observation endpoint requires further verification.
- Higher readmission rates do not necessarily indicate
  poorer quality of care.

The results should not be used directly to calculate
regulatory penalties without refining and approving
the readmission definition.

Formal performance measurements will be conducted
during Phase 2, Task 2.

### Phase 2 — Task 1.4: Monthly Specialty Revenue

Status: Completed

The baseline query returned 312 reporting rows covering
24 billing months.

Validation confirmed that all 136,612 billing records
were accounted for, with no differences between the
reported and source financial totals.

Total charges: 265,274,207.01
Recorded payments: 183,612,932.65
Charge-payment difference: 81,661,274.36
Payment-to-charge ratio: 69.22%

A total of 311 billing records could not be attributed
to a known specialty. These records accounted for
636,177.56 in charges and 0.00 in recorded payments.

The number matches the orphaned billing record count
identified during Phase 1. Further investigation is
required to confirm the underlying cause.

Reporting assumptions:

- Billing month is determined by billed_at.
- Specialty is obtained from the associated encounter.
- All billing records are retained using LEFT JOIN.
- Charges and recorded payments are reported separately.
- Negative amounts are retained pending investigation.
- SUM ignores individual NULL amounts.

Limitations:

- The charge-payment difference does not necessarily
  represent outstanding debt.
- The source has no payment date, so actual monthly
  cash receipts cannot be established.
- Missing encounter or specialty references prevent
  accurate financial attribution.
- Reconciliation confirms the preservation of recorded
  amounts, not their underlying financial accuracy.

Formal performance measurements will be conducted
during Phase 2, Task 2.

### Phase 2 — Task 2: Dataset Scaling and Validation

Status: Scaling and validation completed.

Implemented scale_up.py to generate larger datasets
for performance benchmarking.

The default scale factor of 4 was selected to approximate
HealthTech's expected volume of half a million encounters.

Factor 12 was selected to satisfy the requirement of
testing at three times the default scale.

Dataset sizes (totals reverified against PostgreSQL on 2026-12-02):

- Original: 698,172 total rows.
- Factor 4: 2,670,039 total rows.
- Factor 12: 7,928,351 total rows.

Both scaled datasets passed validation:

- Expected activity row counts confirmed.
- No duplicate activity primary keys.
- Reference tables unchanged.
- Existing orphaned billing references preserved
  proportionally.
- No additional orphaned encounter references detected.

The scaling approach reuses existing patients, providers
and dates. Generated records are intended for performance
testing, not clinical analysis.

Validation script: scripts/validate_scaled.py

Original source CSV files remain unchanged.

### Phase 2 — Task 2: Benchmark Database Preparation

Status: Dataset loading and database validation completed on
2026-12-02 (UTC). Performance benchmarking has not started.

Initial inspection found that healthtech_bench_4 and
healthtech_bench_12 already existed, but neither contained
user tables or a clinical schema. Both databases were reused;
no database creation was necessary during this execution.

Implemented scripts/load_scaled.ps1 for factors 4 and 12.
The script derives the benchmark database name from the factor,
creates the database only if absent, and verifies the connected
database before executing the supplied schema.sql. Because
schema.sql contains DROP SCHEMA, it is executed only when the
clinical schema is absent. An existing schema is never dropped.

The loader reads the supplied load.sql and replaces only its
CSV path literals in memory, targeting the appropriate
/lab/data/scaled/factor_N/ directory. The supplied SQL files
and all CSV files remain unchanged. Schema initialization and
COPY loading run in one transaction, with a second emptiness
check under table locks before COPY. Existing populated
databases are inspected and validated before skipping the
load; unexpected schemas, partial data or failed validation
cause the script to stop without attempting a reload.

Executed the two dataset loads sequentially: factor 4 first,
then factor 12. ANALYZE completed for all eight clinical tables
in both databases, with last_analyze timestamps retained in
the validation evidence.

Verified actual row counts:

| Table       | Original healthtech |      Factor 4 |     Factor 12 |
| ----------- | ------------------: | ------------: | ------------: |
| specialties |                  12 |            12 |            12 |
| departments |                  33 |            33 |            33 |
| providers   |                 318 |           318 |           318 |
| patients    |              40,520 |        40,520 |        40,520 |
| encounters  |             138,688 |       554,752 |     1,664,256 |
| diagnoses   |             255,612 |     1,022,448 |     3,067,344 |
| procedures  |             126,377 |       505,508 |     1,516,524 |
| billing     |             136,612 |       546,448 |     1,639,344 |
| **Total**   |         **698,172** | **2,670,039** | **7,928,351** |

All benchmark table counts match the expected values. The
previously documented total row counts were already correct;
they have now been confirmed against database counts. The
original database was inspected using read-only aggregate
queries and was not modified or reloaded.

Database sizes measured after loading and ANALYZE, using
pg_database_size(current_database()):

| Database            | Size in bytes | PostgreSQL display |
| ------------------- | ------------: | -----------------: |
| healthtech_bench_4  |   310,377,495 |             296 MB |
| healthtech_bench_12 |   892,279,831 |             851 MB |

These are database-level sizes, including tables, primary-key
indexes, catalogs and other database storage overhead. The
JSON evidence records the UTC measurement timestamps.

Validation confirmed:

- All eight tables in each benchmark database have valid
  primary-key indexes; every primary key is distinct and
  non-NULL, with zero duplicate primary keys.
- Orphaned billing encounter references remain at 1,244 for
  factor 4 and 3,732 for factor 12, matching 311 original
  orphaned billing records multiplied by the scale factor.
- Diagnoses and procedures have zero orphaned encounter
  references at both scales. Billing encounter references
  contain no NULL values.
- Each benchmark schema contains exactly eight indexes,
  all belonging to the original primary keys, and no foreign
  keys. No indexes, constraints or data-cleaning rules were added.
- SHA256 checks before and after execution confirm that the
  original CSVs, scaled CSVs and supplied SQL files are unchanged.
- Docker remains limited to 1 CPU and 1 GiB of memory, with
  the CSV and setup SQL bind mounts read-only. PostgreSQL
  resource limits and configuration were not changed.

Error encountered and resolution:

The first factor-4 load committed successfully, but its combined
post-load validation query failed with SQLSTATE 53100. A direct
read-only reproduction reported that PostgreSQL could not resize
a shared-memory segment because no space remained. Docker's
/dev/shm is 64 MiB; the data volume still had 952 GiB available.
The combined validation query exceeded the available
shared-memory capacity.

Changed only the validation reference checks to correlated
primary-key probes using OFFSET 0, avoiding the shared-memory
allocation without changing server settings, Docker limits,
indexes or baseline business queries. Reran the factor-4 loader:
it detected the committed records, validated them and skipped
reloading. The revised validator subsequently passed for both
scales. The original failed-run evidence is retained alongside
its error-resolution record. No unresolved loading or validation
issues remain.

Usage from the project root:

```powershell
powershell -NoProfile -File scripts/load_scaled.ps1 -Factor 4
powershell -NoProfile -File scripts/load_scaled.ps1 -Factor 12
```

Evidence locations:

- [Factor-4 initial load and resolved validation failure](../../results/baseline/default_scale/20261202T153330760Z/)
- [Factor-4 successful validation and skipped reload](../../results/baseline/default_scale/20261202T153523072Z/summary.json)
- [Factor-4 table, key, reference and ANALYZE measurements](../../results/baseline/default_scale/20261202T153523072Z/database_validation.json)
- [Factor-12 successful load and validation](../../results/baseline/3x_scale/20261202T153618049Z/summary.json)
- [Factor-12 table, key, reference and ANALYZE measurements](../../results/baseline/3x_scale/20261202T153618049Z/database_validation.json)
- [Docker and PostgreSQL environment](../../results/baseline/environment_validation.json)
- [Read-only original database counts](../../results/baseline/source_database_verification.json)
- [Final preservation checks](../../results/baseline/postflight_validation.json)

Each run retains aggregate-only preflight information, input
hashes and validation SQL. Successful load transactions also
retain the generated load SQL and its aggregate output. The
timing output from supplied load.sql describes loading and
setup only; it is not a business-query performance benchmark.
No clinical records or credentials were exported. No Git
commits, pushes, query optimization or performance benchmarking
were performed.

### Phase 2 — Task 2: Baseline Measurement Methodology

On 2026-12-02 the user reviewed the measurement methodology and
authorized a provisional cold-buffer procedure. The official
programme shared measurement template and official cold-run
instructions were not found in the project. Local JSON evidence
is used provisionally; the procedure below comes from the user's
explicit instructions, rather than the missing programme material.

Implemented scripts/run_measurements.ps1 with Prepare and Run
modes. Prepare generates reviewable SQL and manifests without
database access. Run requires -ProcedureReviewed. The authorized
baseline invocation is:

```powershell
powershell -NoProfile -File scripts/run_measurements.ps1 -Mode Run -ProcedureReviewed -TimeoutSeconds 120
```

The runner processes scale factors 4 and 12, and all four queries,
sequentially. A project-wide file lock prevents overlapping runner
instances, and database activity guards reject observable competing
client work. Other applications must also remain idle; the runner
cannot prevent an unrelated application from starting work later.

For each query/database pair:

1. Verify the approved benchmark database identity and check for
   competing client work before restarting.
2. Restart only the existing local healthtech_de04 container,
   without deleting containers, volumes or data.
3. Poll pg_isready until ready, with a configurable readiness
   deadline (90 seconds by default).
4. Open a psql session and execute the unchanged original reporting
   statement as the cold-buffer measurement. Only target/activity
   guards that read system metadata precede it after restart;
   no clinical/reporting table scans or priming runs occur first.
5. Execute one untimed priming run, then exactly five warm runs
   in the same psql session.
6. Calculate the numeric median only when all five warm executions
   succeed; otherwise leave the median NULL.
7. Execute EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) separately and
   retain the executed plan when successful.

Database sizes, exact table counts, current relevant settings,
indexes and ANALYZE timestamps are collected before the first
restart at each scale. CPU, memory and shared-memory limits are
recorded before and after each scale. Original query SHA256 hashes
are recorded and checked repeatedly. Every original reporting
statement is preserved verbatim in generated execution SQL, with
no LIMIT, outer COUNT wrapper, added indexes or optimization.

PostgreSQL restart resets its shared buffer cache but does not
guarantee operating-system caches are cleared. These measurements
are labelled cold-buffer, not fully cold-disk timings. No operating-
system cache-clearing commands are used.

psql's timing facility measures only the reporting statement,
excluding BEGIN, target/activity guards, COMMIT, connection setup,
restart and readiness. Its elapsed time includes server processing,
result transfer and psql client handling. Report output is discarded
inside the container with `\o /dev/null`. The instrumented plan's
Execution Time is recorded separately and excluded from the warm
median. All reporting executions use read-only transactions.

TimeoutSeconds defaults to 120 seconds and is configurable. A
client-side watchdog covers each execution stage, including guard
and output handling. At its deadline the runner cancels only its
own uniquely named backend through pg_cancel_backend, with a
30-second cancellation grace period. It does not set statement_timeout
or change any PostgreSQL configuration. A timed-out execution has
NULL elapsed_ms even if psql emits a duration while canceling.
Control SQL has a separate 20-second process timeout and 5-second
kill grace. Recoverable SQL failures are recorded and the remaining
stages are attempted; broken sessions mark later stages not attempted.
Only this runner's connection may be terminated during cleanup.

Each stage retains its status, SQLSTATE, timeout flag, UTC timestamps
and actual timing when successful. Shared-memory/storage errors,
cancellations and failed executions are retained as failures, with
no substitute timings. Evidence is checkpointed after each stage.
Clinical report rows and credentials are not persisted.

The scaled datasets reuse existing patient IDs and encounter dates.
This can increase readmission self-join workloads disproportionately
as encounter copies increase. Timing comparisons describe the
synthetic datasets and should not be interpreted as general linear
scaling estimates for additional unique patients or date ranges.

For reuse with the reporting layer, the runner supports Layer,
QueryDirectory, SchemaName and TableNames parameters, plus the
allowlisted healthtech_reporting database prefix. The reporting
query contract remains one SELECT/WITH statement inside a read-only
transaction. Reporting runs have a separate results/reporting output
root. Baseline and reporting runs share the same concurrency lock.

PostgreSQL facility references:

- [psql output redirection and statement timing](https://www.postgresql.org/docs/16/app-psql.html)
- [EXPLAIN ANALYZE and BUFFERS](https://www.postgresql.org/docs/16/sql-explain.html)
- [Backend query cancellation](https://www.postgresql.org/docs/16/functions-admin.html)

### Phase 2 — Task 2: Baseline Benchmark Results

Status: Completed successfully on 2026-12-02 (UTC), using the reviewed provisional cold-buffer procedure and a 120-second execution-stage deadline.

All eight query/scale combinations completed successfully: eight cold-buffer executions, eight untimed priming executions, forty warm executions, and eight separate executed JSON plans with BUFFERS. All 64 reporting-statement executions succeeded. No baseline execution timed out or reported a shared-memory or other SQL error. No failed timing was substituted or excluded from a warm median.

Actual statement timings below are in milliseconds. Warm timings are listed in execution order; medians use all five successful warm timings. Full precision, per-stage UTC timestamps, restart/readiness evidence, original SQL hashes, database row counts and plan locations are retained in the JSON evidence.

| Query                            | Factor | Cold-buffer ms | Warm 1–5 ms                                           | Warm median ms | Status  |
| -------------------------------- | -----: | -------------: | ----------------------------------------------------- | -------------: | ------- |
| specialty_activity               |      4 |       5274.976 | 2911.773, 4018.741, 4730.056, 3564.370, 3026.570      |       3564.370 | Success |
| diagnosis_procedure_combinations |      4 |      10339.846 | 9046.214, 9093.218, 10738.641, 9805.943, 14541.894    |       9805.943 | Success |
| readmission_rates                |      4 |       5635.914 | 5613.332, 5699.640, 5393.189, 5045.608, 5423.356      |       5423.356 | Success |
| monthly_specialty_revenue        |      4 |       3678.968 | 2683.029, 3153.098, 2843.826, 3101.410, 3143.429      |       3101.410 | Success |
| specialty_activity               |     12 |      13749.281 | 13505.108, 14200.669, 13501.024, 15359.314, 13320.245 |      13505.108 | Success |
| diagnosis_procedure_combinations |     12 |      34415.095 | 31652.584, 32878.694, 30299.752, 33736.318, 30697.169 |      31652.584 | Success |
| readmission_rates                |     12 |      32317.932 | 33520.093, 45286.992, 27252.584, 35113.928, 28464.331 |      33520.093 | Success |
| monthly_specialty_revenue        |     12 |      13937.928 | 6373.100, 7037.873, 6873.700, 6553.990, 6397.926      |       6553.990 | Success |

Read-only postflight checks confirmed unchanged benchmark table counts, index definitions and recorded PostgreSQL settings. All original reporting-query SHA256 hashes match the pre-run values; the executed runner hash also matches its saved provenance. Container limits remained 1 CPU, 1 GiB RAM and 64 MiB shared memory. The original healthtech database was never an SQL target, and neither source records nor query files were modified. No indexes, optimizations, configuration changes, volume deletion, Git commits or pushes were performed.

A separate post-benchmark watchdog safety check executed SELECT pg_sleep(3) with a one-second client deadline. It was canceled with SQLSTATE 57014, recorded NULL as its valid elapsed timing, and the same session subsequently executed SELECT 1 successfully. This intentional safety-test cancellation is excluded from every baseline timing and failure count.

The missing official shared measurement template, potentially warm OS caches, reused patient IDs/dates, and inability to exclude all unrelated background activity remain methodological limitations. No optimization recommendations are made at this stage.

Evidence:

- [Combined actual measurements and postflight verification](../../results/baseline/benchmark_summary_20261202T160730746Z.json)
- [Factor-4 execution manifest](../../results/baseline/default_scale/measurements/run_20261202T160730746Z/measurements.json)
- [Factor-12 execution manifest](../../results/baseline/3x_scale/measurements/run_20261202T160730746Z/measurements.json)
- [Separate watchdog safety validation](../../results/baseline/safety_checks_20261202T160730746Z/safety_validation.json)

Each query directory contains the generated stage SQL, cold/prime/warm/plan JSON execution records and explain_analyze_buffers.json. The programme template was not invented; the local JSON schema remains provisional.

### Phase 2 — Task 2: Execution-Plan Study

Status: All eight saved baseline execution plans analyzed and documented on 2026-12-02 (UTC).

Expanded [execution_plan_study_notes.md](execution_plan_study_notes.md) into the comprehensive study document for all four queries at factors 4 and 12. Every plan has the same eight-part analysis, actual JSON row/timing/buffer/storage values and source links. Included four scale comparisons, an eight-plan summary separating EXPLAIN execution from official cold-buffer/warm-median measurements, beginner terminology, lessons and available prompts. All eight original JSON plans were reopened. The earlier abbreviated note's factor-4 diagnosis/procedure estimate is corrected to 931,688 estimated versus 948,072 actual joined rows.

Main observations:

- All eight plans use sequential table access. Specialty Activity changes from serial to parallel input at factor 12, with final aggregation still serial. Estimated groups remain 315,360 versus 864 actual; sort space grows from 26,104 to a combined reported 78,328 kB.
- Diagnosis/Procedure Combinations retains two shared parallel hash joins. Whole joined rows grow from 948,072 to 2,844,216, with both hashes increasing from four to sixteen batches. Temporary reads/writes grow from 11,965/12,053 to 47,474/47,772. Final groups are estimated exactly at 555.
- Readmission Rates keeps its main patient self-join serial. Qualifying pairs grow ninefold, from 699,264 to 6,293,376, while eligible discharges grow threefold. Reused patient IDs/dates make this a synthetic scaling limitation. Deduplication grows from 5 to 21 batches and from 3,728 to 109,960 kB reported disk usage.
- Monthly Specialty Revenue changes from sorting detail before partial sorted aggregation to partial hashed aggregation before an in-memory state sort. At factor 12 the partial aggregate uses one batch, 657 kB memory and zero disk; the encounter join still uses sixteen batches and generates temporary I/O.
- Separate EXPLAIN execution times (factor 4 / factor 12, ms): Specialty Activity 3,375.878 / 14,254.755; Diagnosis/Procedure Combinations 9,864.297 / 45,218.026; Readmission Rates 7,830.988 / 36,025.205; Monthly Specialty Revenue 3,172.395 / 8,855.760. These instrumented results do not replace official cold-buffer/warm-median values above.

The document addresses parallel averages, overlapping/inclusive timings, cumulative buffers, temporary I/O versus disk footprint, shared/private hashes and JIT differences. It preserves three available earlier analysis prompts and the supplied factor-12 diagnosis/procedure prompt. Historical readmission/revenue prompts were unavailable and were not invented. No plan was missing or unreadable.

This was an offline documentation task. No SQL was executed; no database contents, indexes, PostgreSQL settings, original SQL or benchmark evidence were modified. No optimization, staging, commit or push was performed.

Remaining Phase 2 activities: complete the documented data-quality diagnosis and business-impact assessment, reconcile reporting assumptions/exclusions, and consolidate baseline findings for architecture/design work. The official programme measurement template and cold-run instructions remain unavailable; reconcile provisional evidence if later supplied. Baseline benchmarking and this plan study are complete; the broader Phase 2 assessment is not declared complete here.

### Phase 2 - Task 3: Data Quality and Integrity Investigation

Status: Completed against original healthtech.clinical on 2026-12-02 (UTC); consolidated findings await user review. Phase 3 has not begun.

Implemented [01_data_quality_investigation.sql](../../sql/03_data_quality/01_data_quality_investigation.sql), one consolidated target-guarded REPEATABLE READ READ ONLY investigation. The final batch completed 29 aggregate evidence sections without SQL errors or timeout. Existing relationship/normalization checks were reused, and their key counts reconciled rather than unnecessarily reimplemented.

Created:

- [Consolidated findings](../diagnosis/data_quality_findings.md): seventeen classified findings, detection/evidence/counts/percentages, business/reporting impact, risk priorities, overlap and evidence limitations.
- [Provider history recoverability](../architecture/provider_history_recoverability.md): measured monthly coverage, recoverable event observations, confidence and unrecoverable assignment periods.
- [Execution evidence](../../results/data_quality/investigation.json) and [validation/preservation evidence](../../results/data_quality/validation.json).

Main results:

- Remaining provider specialty/department and procedure-provider relationships are fully valid. Encounter departments have 57,434 NULLs and zero orphans; 81,254 valid references remain.
- Across all 50 columns, NULLs occur only in patient sex (3,372), encounter discharge (565) and encounter department (57,434). No empty/whitespace-only strings occur; 277 patient last names have edge whitespace. No patient names or DOBs were exported.
- Complete exact duplicate candidates: 115 core-demographic patient groups (230 rows), 111 including location (222 rows), 261 encounter groups (522 rows), 2,100 diagnosis groups (4,200 rows), and 420 billing groups (840 rows). No duplicate NPI/procedure keys were found. Case/edge-whitespace comparison produces 392 location-demographic patient groups (784 rows). These are candidates, not confirmed duplicates.
- Sex representations mix case, labels and numeric codes; numeric mappings are unresolved. Seventeen diagnosis code families contain punctuation variants. No source categories/codes were changed.
- There are 180 reversed encounter intervals, 1,645 registrations before DOB and 139 encounters before matched DOB. All 314 diagnosis-after-discharge and 159 procedure-after-discharge flags belong to reversed encounter intervals; none occur on nonreversed intervals.
- The original 132,249 eligible readmission encounters reconcile: exclusions are 95 orphan patients, 565 missing discharges, 180 reversed intervals and 5,599 insufficient follow-up. Planned/transfer/expired dispositions remain definition limitations requiring clinical review.
- Billing screens find 141 negative charges within 577 payment-above-charge rows, and 36,256 paid-labelled rows below positive charge amounts. Partial payments/credits/status lifecycle remain unresolved; no fraud/error assumption is made. Orphan billing remains 311 records/636,177.56 charges/zero payments.
- Coverage gaps overlap: 2,806 encounters lack all three child types; another 51,346 lack procedures only. There are 1,515 encounters with multiple true primary diagnoses; primary flags have no NULLs. The 208 procedure/encounter provider differences have no cases with both providers valid.
- Department history is absent from September 2024-June 2025. July 2025-August 2026 contains 81,106 valid dated provider/department observations; 29 providers have multiple departments, with 50 ambiguous provider-days and 98 multi-department provider-months. No local history/audit snapshots were found. Full effective-dated assignments cannot be reconstructed from these observations.

Validation: 22 assertions passed, including totals/partitions, previous reporting reconciliation, source snapshot digests and an independent post-transaction digest check. All 132 protected existing SQL/script/source-CSV/baseline-JSON files match their pre-investigation hashes. The final evidence records the executed SQL hash and source-only target. The stopped existing container was started; no container recreation, configuration/resource change or volume deletion occurred.

No original records, CSVs, schema, indexes, PostgreSQL settings, reporting queries, benchmark evidence or reporting architecture were modified. No staging, commit or push was performed.

Remaining before moving forward: user review of consolidated findings and unresolved business semantics (duplicate adjudication, code/sex mappings, billing lifecycle/credits, primary diagnosis grain, clinical readmission definition and authoritative provider history). The standalone programme brief was unavailable; README roadmap/business requirements were used. Task 3 investigation is complete within available evidence; unresolved interpretations are explicitly documented rather than fabricated.

### Phase 3.1 — Decision 3.1.1: Specialty attribution

**Status:** Working assumption adopted and documented for this project; not a verified client policy.

The project adopts encounter-level specialty attribution as its reporting assumption rather than using the provider's current specialty.

Documented the rule in [business_requirements.md](../architecture/business_requirements.md), Section 6.1.

The adopted rule uses `encounters.specialty_id` for:

- Monthly specialty activity, using the specialty recorded on each encounter.
- Readmission rates, using the specialty on the original discharge encounter.
- Monthly specialty revenue, using the specialty on the encounter linked to each billing record.

The network-wide diagnosis/procedure combination report is not changed because its current requirement does not group by specialty.

Evidence: 1,397 of 138,448 comparable encounters (1.01%), involving 314 providers, have an encounter specialty that differs from the provider's current specialty. This establishes a disagreement, not which value is authoritative. The provider record stores current specialty rather than effective-dated specialty history, so encounter specialty is the more appropriate provisional event-level source.

The decision is explicitly documented as a working assumption, not an externally approved HealthTech decision. Missing or unmatched specialty references are to remain visible as unknown/unattributed rather than being silently dropped or backfilled from current provider specialty. This adopted project assumption applies to operational and financial attribution; it does not establish a verified client policy or require client confirmation before project implementation. Its limitations must be disclosed when presenting results.

No source data, baseline query, schema, reporting DDL or architecture was changed as part of this decision. No implementation has started.

### Phase 3.1 — Decision 3.1.2: Patient identity and unmatched references

**Status:** Working assumption adopted and documented.

The project adopts verified patient identity as the requirement for patient-level reporting metrics.

The rule is documented in `docs/architecture/business_requirements.md`, Section 6.2.

Phase 2 evidence established:

- Total encounters: 138,688.
- Valid patient references: 138,593.
- Orphaned patient references: 95.
- Distinct orphaned patient IDs: 92.
- NULL patient references: 0.

The adopted approach includes all eligible encounters in encounter-volume reporting but counts distinct patients only when their identifiers match records in the patients table.

Readmission calculations will use verified patient identities only. Diagnosis/procedure combinations and billing records will not be excluded solely because of unresolved patient references.

The existing monthly specialty activity query counts orphaned patient identifiers because it does not validate patient references. The existing readmission query excludes orphaned references through an INNER JOIN to patients.

These differences must be considered during Phase 6 reporting validation.

No artificial patient identities will be created, and no source data will be modified.

No reporting tables, implementation DDL or reporting architecture have been created.

### Phase 3.1 — Decision 3.1.3: Readmission business rules

**Status:** Working assumptions adopted and documented.

The project adopts a 30-day encounter-based readmission calculation following the definition provided in the DE04 lab brief.

The rules are documented in `docs/architecture/business_requirements.md`, Section 6.3.

The adopted approach includes:

- All three visit types: outpatient, inpatient and emergency.
- Verified patient identities only.
- Non-NULL admission and discharge dates.
- Discharge dates greater than or equal to admission dates.
- Subsequent encounters occurring strictly after discharge and within an inclusive 30-day window.
- Exclusion of same-day returns because encounter timestamps are unavailable.
- Independent assessment of each eligible discharge.
- Counting each qualifying discharge once, regardless of the number of subsequent returns.
- Retention of planned-readmission, transferred and expired disposition labels in the primary calculation because the available evidence does not support reliable exclusions.
- Attribution to the specialty recorded on the original discharge encounter.
- Exclusion of discharges without a complete 30-day observation period from both numerator and denominator.

Phase 2 baseline evidence:

- Total encounters: 138,688.
- Orphaned patient references: 95.
- Missing discharge dates: 565.
- Reversed date intervals: 180.
- Insufficient follow-up (first exclusion reason): 5,599.
- Total excluded encounters: 6,439.
- Eligible discharges: 132,249.
- Discharges followed by at least one qualifying readmission: 32,471.
- Network-wide baseline readmission rate: 24.55%.

The observation endpoint is based on the maximum recorded admission date and remains provisional because complete source-data coverage has not been independently established.

The resulting metric is a project-defined encounter-based readmission measure, not a validated regulatory penalty rate.

These rules are working assumptions adopted for the project and are not represented as externally approved HealthTech clinical policies.

No source data, baseline SQL, reporting schema or reporting tables were modified. No implementation has started.

### Phase 3.1 — Decision 3.1.4: Financial reporting definitions

**Status:** Working assumptions adopted and documented.

The project adopts separate reporting of billed charges and recorded payments for the Monthly Revenue by Specialty report.

The rules are documented in `docs/architecture/business_requirements.md`, Section 6.4.

The adopted approach includes:

- Sum `charge_amount` and `paid_amount` as separate measures.
- Use `billed_at` as the reporting date for both measures.
- Attribute billing records using the specialty recorded on their associated encounters, consistent with Section 6.1.
- Retain billing records with unmatched encounter references in an unknown or unattributed specialty group.
- Count each billing record once, regardless of how many billing records are associated with an encounter.
- Preserve negative charges and payments exceeding charges.
- Include recorded payments regardless of payment-status labels.
- Do not automatically interpret the difference between charges and payments as outstanding debt.
- Preserve missing financial amounts as unknown rather than automatically converting them to zero.

Phase 2 evidence identified:

- 141 negative charge records.
- 577 records with payments exceeding charges.
- 36,256 records labelled paid with payments below positive charges.
- 311 billing records with unmatched encounter references.
- 636,177.56 in recorded charges associated with unmatched billing records.

The source does not contain a separate payment date or adjustment amount. Consequently, the report measures billed charges and recorded payments associated with bills issued during each reporting month. It cannot establish actual monthly cash receipts or fully reconciled accounting revenue.

Financial amounts must not be multiplied by diagnosis or procedure relationships during reporting joins.

No source data, baseline queries or reporting tables were modified. No implementation has started.

### Phase 3.1 — Decision 3.1.5: Diagnosis and procedure reporting rules

**Status:** Adopted and documented; progress entry added during the 2026-12-03 Phase 3.8 consolidation.

The existing decision is recorded in [business_requirements.md](../architecture/business_requirements.md), Section 6.5, and reflected in the accepted [bridge design](../architecture/bridge_design.md). This entry records that decision without changing it.

Include primary and secondary diagnoses and all recorded procedures with usable codes and valid encounter references. Pair distinct diagnosis and procedure codes through their shared encounter, counting each distinct code pair once per encounter. Exclude missing codes and nonexistent encounter references from the combination metric while retaining data-quality evidence. Preserve original codes; use only confirmed safe normalization in separate comparison values and do not assume clinical validity without an authoritative reference.

Keep combination counts separate from financial measures. Co-occurrence within an encounter does not establish that a procedure treated a diagnosis.

No source data, SQL, reporting DDL or database changes are part of this log update.

### Phase 3.2 — Reporting architecture decision

**Status:** Architecture decision accepted; documentation prepared.

The project has selected a separate PostgreSQL reporting database within the existing PostgreSQL instance.

The accepted topology, controlled ETL data flow, shared-resource limitations and performance approach are documented in the [architecture overview](../architecture/architecture_overview.md). The decision and alternatives remain in [ADR-001](../adrs/ADR-001-reporting-database.md). Business requirements and adopted rules remain in [business_requirements.md](../architecture/business_requirements.md), including Sections 6.1–6.5.

No database was created, no DDL was written or executed, and the original clinical database remains unchanged.

**Next:** Complete the remaining Phase 3 design decisions before beginning Phase 4 implementation.

### Phase 3.3 — Fact-table grain decision

**Status:** Accepted; design documented. No reporting DDL created.

The project owner approved the proposed fact-table grain definitions.

The decision is documented in:

- `docs/architecture/grain_definition.md`
- `docs/adrs/ADR-002-separate-encounter-and-billing-facts.md`

The adopted design contains:

1. **Encounter fact (`fact_encounter`):** One row per unique clinical encounter identified by `encounter_id`. Supports Monthly Specialty Activity and Readmission Rates.

2. **Billing fact (`fact_billing`):** One row per unique billing record identified by `billing_id`. Supports Monthly Revenue by Specialty while preserving individual charges and recorded payments.

3. **Encounter-diagnosis bridge:** One row per distinct encounter-diagnosis code association.

4. **Encounter-procedure bridge:** One row per distinct encounter-procedure code association.

Diagnosis-procedure combinations will be derived through the shared encounter relationship. Each distinct code pair will contribute only once per encounter.

The design keeps encounter counts and financial measures separate to prevent double-counting through one-to-many relationships.

No reporting tables, DDL scripts or physical bridge structures have been created. No source data, original clinical schema or baseline queries were modified.

**Next:** Identify the reporting dimensions and their attributes, then continue the remaining Phase 3 modelling decisions before beginning Phase 4 implementation.

### Phase 3.4 — Fact and Dimension Identification

**Status:** Accepted; logical design documented.

The project owner approved seven reporting dimensions:

- `dim_date`
- `dim_specialty`
- `dim_patient`
- `dim_provider`
- `dim_visit_type`
- `dim_diagnosis`
- `dim_procedure`

The dimension design is documented in [dimension_design.md](../architecture/dimension_design.md).

The date and specialty dimensions will be shared between the encounter and billing fact tables.

The date dimension will support multiple date roles, including admission, discharge and billing dates.

The patient dimension will retain only the identifiers required for patient-level reporting, avoiding unnecessary duplication of personal information.

The provider dimension will use SCD Type 2 to maintain department assignment history, with department and hospital descriptive attributes deliberately denormalized into the dimension.

Recorded encounter departments must remain distinguishable from provider department assignments.

Payer type, payment status, admission source and discharge disposition will remain descriptive attributes in their respective fact tables.

Diagnosis and procedure dimensions will support the previously approved encounter-level bridge structures.

Missing and unmatched references will remain visible without silently excluding encounter or billing records.

The adopted design balances reporting simplicity, data integrity, privacy and analytical performance.

Physical constraints, bridge implementation, provider-history rules and pre-computation remain subject to subsequent design tasks.

No SQL scripts, reporting tables or source data were modified.

**Next:** Phase 3.5 — Detailed diagnosis and procedure bridge-table design.

### Phase 3.5 — Diagnosis and Procedure Bridge-Table Design

**Status:** Accepted; logical design documented.

The project adopts two independent bridge tables to represent the many-to-many relationships between encounters, diagnoses and procedures.

The decision is documented in:

- [Bridge-table design](../architecture/bridge_design.md)
- [ADR-003](../adrs/ADR-003-diagnosis-procedure-bridges.md)

Accepted structures:

- `bridge_encounter_diagnosis`: One row per distinct encounter-diagnosis code association.
- `bridge_encounter_procedure`: One row per distinct encounter-procedure code association.

Both bridge tables will use composite primary keys and foreign keys referencing the encounter fact and relevant clinical code dimension.

Repeated encounter-code associations will be represented once. Missing codes and unmatched relationships will be excluded from the bridge structures but retained as data-quality evidence.

Diagnosis-procedure combinations will be derived through the shared encounter relationship, with each distinct pair contributing once per encounter.

Phase 2 evidence:

- 237,018 raw joined occurrences.
- 235,126 distinct encounter-code pair occurrences.
- 1,892 redundant pair occurrences.
- 555 distinct network-wide diagnosis-procedure combinations.

The design protects the encounter fact grain and keeps financial measurements separate from diagnosis and procedure associations.

Individual source occurrence details are not represented in the bridge grain. The original source records remain unchanged.

No reporting DDL, loading scripts or database changes were implemented.

**Next:** Phase 3.6 — Provider department history and SCD Type 2 design.

### Phase 3.6 — Provider Department History and SCD Type 2

**Status:** Accepted; logical design documented.

The project adopts Slowly Changing Dimension Type 2 to preserve observed provider department assignment history.

The decision is documented in:

- [Provider history design](../architecture/provider_history_design.md)
- [ADR-004](../adrs/ADR-004-provider-department-history.md)

Phase 2 evidence:

- 138,688 source encounters.
- 57,434 encounters without recorded departments.
- 81,254 encounters with valid recorded departments.
- 81,106 valid provider, date and department observations.
- 29 providers observed in multiple departments.
- 50 ambiguous provider-day combinations.

The adopted design includes:

- A new surrogate key for each observed department assignment version.
- Timestamp-based validity boundaries.
- Half-open validity intervals.
- A current-version indicator.
- At most one current version per provider.
- Non-overlapping historical versions.
- Atomic expiration and insertion of assignment versions.
- Idempotent processing of unchanged assignments.
- Deliberate denormalization of department and hospital attributes.

Provider assignment tracking will begin from the first captured snapshot.

Recorded encounter departments will remain distinguishable from provider assignment history.

Unsupported historical assignments will remain unknown. Current provider information will not be used to fabricate missing historical assignments or effective dates.

Periodic snapshots cannot establish every change occurring between refreshes. This limitation will be disclosed in the final deliverables.

No reporting DDL, refresh SQL or database changes were implemented.

**Next:** Phase 3.7 — Pre-computation, refresh scheduling and concurrency strategy.

### Phase 3.7 — Pre-computation, Refresh and Concurrency

**Status:** Accepted; logical design documented.

The project owner approved the pre-computation, refresh scheduling and concurrency strategy.

The decisions are documented in:

- [Refresh design](../architecture/refresh_design.md)
- [ADR-005](../adrs/ADR-005-precomputed-reporting-summaries.md)
- [ADR-006](../adrs/ADR-006-refresh-concurrency.md)

The adopted design includes:

- Four physical reporting summary tables supporting the required business reports.
- Pre-computed encounter-level readmission eligibility and outcome indicators.
- Daily refreshes scheduled for 02:00 Ghana time (UTC).
- Support for manual refreshes.
- Full extraction using a consistent, read-only source snapshot.
- Preservation of existing surrogate keys and accumulated provider history.
- Transaction-level PostgreSQL advisory locking.
- Non-blocking rejection of overlapping refresh attempts.
- Atomic publication of reporting changes.
- Transactional DELETE and INSERT operations for rebuilding summaries.
- Rollback and preservation of previously committed results following failure.
- Visibility of the last successful refresh timestamp.

The refresh schedule is an engineering assumption rather than a confirmed HealthTech off-peak period.

Full extraction is selected because reliable source-wide change tracking is unavailable.

Summary-table performance, refresh costs, concurrency protection and reader availability must be demonstrated during implementation and validation.

The project has now documented six architecture decision records covering the reporting database, fact-table grain, bridge structures, provider history, pre-computation and refresh concurrency.

No reporting DDL, ETL scripts or database changes were implemented.

**Next:** Phase 3.8 — Final reporting architecture and design review.

### Phase 3.8 — Final Reporting Architecture and Design Review

**Date:** 2026-12-03
**Status:** Complete — Phase 3 design documentation is consistent and ready for Phase 4 implementation.

Reviewed the approved [consolidated reporting model](../architecture/reporting_model.md) against the Phase 3 business requirements, grains, dimensions, bridges, provider history, refresh design and all six ADRs. Created [reporting_erd.md](../architecture/reporting_erd.md) with the consolidated ERD and matching table definitions, and updated the [architecture overview](../architecture/architecture_overview.md) to reference both consolidated documents.

Review confirmed:

- Seven dimensions, two facts, two independent bridges and four reporting summaries use consistent table names, columns and declared grains.
- Nullable patient/provider fact keys, unknown date/specialty/visit-type members and integer clinical-code keys follow the approved consolidated model. Earlier provisional descriptions are aligned with that specification.
- Encounter-level specialty attribution, matched patient counting, adopted readmission rules, distinct code-pair counting, preservation of orphan facts and unmodified financial amounts remain unchanged.
- Observed SCD Type 2 history remains separate from recorded encounter departments; unsupported historical assignments remain unknown.
- Daily 02:00 UTC refreshes use consistent read-only extraction, stable keys, serialized execution, atomic publication and rollback protection.
- Exactly six existing ADRs (ADR-001 through ADR-006) contain status/date/decision-owner metadata and the headings Context, Decision, Alternatives considered, Consequences and What this survives. No ADRs were added or changed.
- Validation confirmed all 15 table definitions and the ERD match the approved model, 85 internal Markdown references resolve, and `git diff --check` passes. Decision 3.1.5 is now recorded, and Decision 3.1.1 correctly describes an adopted project assumption rather than a client-confirmation prerequisite or verified client policy.

**Design conflicts:** None unresolved. The consolidated model resolves earlier provisional implementation options without changing approved decisions. Publication metadata's physical name, columns and key, along with detailed indexes and constraint implementation, remain Phase 4 details; atomic update of the last successful refresh and source snapshot timestamps is required.

**Completion boundary:** Phase 3 design is complete. Reconciliation, report correctness, history preservation, idempotency, concurrent-refresh protection, rollback, reader availability and performance at both required dataset scales still require implementation and validation. Observed history, source coverage, financial interpretation and shared-resource limitations remain disclosed in the accepted designs.

This consolidation changed documentation only. No database access, DDL creation/execution, SQL or source CSV changes, business-rule changes, commit or push occurred.

**Next:** Phase 4 — implement the reporting tables, constraints and indexes against the approved model and consolidated ERD.

### Phase 4 — Reporting Tables and ERD

**Status:** Complete.

The reporting database and schema (`healthtech_reporting.reporting`) contain seven dimensions, two facts, two bridges, four summaries and publication metadata, following the [reporting model](../architecture/reporting_model.md) and [Phase 4 DDL](../../sql/04_reporting_ddl/).

### Phase 5 — ETL, Provider History and Reliable Refresh

**Status:** Complete — actual refresh and validation succeeded on 2026-12-04.

Local execution evidence in `logs/refresh.log` records successful actual refreshes, most recently at **11:45:32 UTC**:

- Extracted **698,172 records across all eight source tables** using one consistent read-only snapshot; retained all 138,688 encounters and 136,612 billing records.
- Passed encounter/billing reconciliation, dimension mappings, bridge integrity, billing and summary reconciliation, provider SCD integrity and stable-key validation, including independent provider-mapping checks.
- Repeated the same staged load and verified **exact equality across all 15 data tables** (seven dimensions, two facts, two bridges and four summaries). Publication metadata timestamps are excluded. No duplicate provider versions or other data rows were introduced.

The [refresh script](../../scripts/refresh_reporting.py) publishes reporting data and metadata atomically under the shared advisory lock. The [refresh design](../architecture/refresh_design.md) documents the schedule, failure handling, safe retry and reader availability. All 11 focused provider-mapping tests passed using read-only synthetic SQL fixtures.

**Provider mapping limitation:** All 138,688 encounter provider-version keys remain NULL. The first assignment observation is 2026-12-04, while the latest encounter is 2026-08-31. Independent validation categorized 240 encounters as having missing or unmatched source provider IDs and 138,448 as predating the first observed version; the other two unresolved categories were zero. All 81,254 recorded encounter departments remain preserved independently of provider keys. The 81,106 valid historical provider/date/department observations include 50 conflicting provider-days covering 114 encounters; they establish event associations, not exclusive assignment intervals. The [approved history design](../architecture/provider_history_design.md) therefore prohibits backdating versions or fabricating historical assignments; see the [recoverability evidence](../architecture/provider_history_recoverability.md).

**Next:** Phase 6 — reporting accuracy validation. Phases 6–10 remain pending; Phase 5 refresh checks do not replace that work.

### Phase 6 — Reporting Accuracy Validation

**Status:** COMPLETED on 2026-12-04 (UTC).

Completed the baseline/business-rule inspection, created the four
[reporting queries](../../sql/07_reporting_queries/), and reconciled the
original source results against the reporting layer. The
[Phase 6 final summary](../../results/validation/phase6_final_summary.md)
consolidates the actual SQL, aggregate evidence, results and limitations.

Completion evidence:

- [Initial comparison](../../results/validation/phase6_initial_comparison/comparison_summary.md):
  all 864 specialty-activity groups, 555 diagnosis-procedure pairs,
  12 readmission specialty groups and 312 monthly revenue groups match
  under the adopted rules. The expected raw-versus-valid patient
  difference affects 88 groups and reduces summed report-cell counts
  by 95; these sums are not network-wide distinct patient totals.
  Both databases reproduce **32,471 / 132,249 = 24.55%** readmissions.
- [Encounter and mapping validation](../../results/validation/phase6_mapping_validation/mapping_validation_summary.md):
  **69 checks passed**. All 138,688 encounters have exactly one fact;
  source identifiers are preserved; 138,593 valid patient references
  map correctly and 95 unmatched references have NULL patient keys.
  All 81,254 non-NULL recorded departments remain intact. All provider
  keys correctly remain NULL: 240 unmatched-provider references and
  138,448 encounters predating observed history. Historical assignments
  were not reconstructed or backdated.
- [Billing integrity](../../results/validation/phase6_billing_validation/billing_validation_summary.md):
  **63 checks passed**. All 136,612 billing records remain distinct,
  with exact individual charges, payments and encounter associations.
  Totals match at 265,274,207.01 charges and 183,612,932.65 payments;
  141 negative-charge records and 577 overpayment records are preserved.
  All 311 orphan bills retain NULL encounter keys, with 636,177.56 in
  charges. No billing multiplication was found. No NULL financial
  amounts existed in this snapshot, so that scenario was not observed
  empirically.
- [Edge-case validation](../../results/validation/phase6_edge_cases/edge_case_validation_summary.md):
  **48 comparison/static checks passed**. All 253,512 diagnosis and
  126,377 procedure bridge associations match; repeated source codes
  collapse correctly. All four readmission boundaries have observed
  isolating cases: same-day/day-31 returns are excluded and days 1/30
  qualify. All 138,688 eligibility/outcome flag pairs match source.
  The 5,599 incomplete windows are excluded, including 708 with visible
  returns. All 419 multiple-bill encounters retain both bills, and
  8,395 indexes with multiple qualifying returns count once each.
  Shared returns across overlapping discharge windows remain valid.

Deliverables include the four reporting queries, source/reporting
validation SQL in [sql/08_validation/](../../sql/08_validation/), eight
initial report CSVs, mapping/billing/edge-case aggregate evidence and
the linked final summary. No unexplained Phase 6 discrepancies remain.

**Reused evidence:** Phase 5 idempotency was not unnecessarily rerun.
The existing [refresh log](../../logs/refresh.log) records exact equality
across all 15 data tables at **11:45:11 UTC on 2026-12-04**, followed by
successful completion at **11:45:32 UTC**; publication metadata timestamps
are excluded. Task 6.6 also reused completed mapping and billing-integrity
evidence while adding only the requested edge-case comparisons.

All Phase 6 database executions used verified read-only transactions;
no source/reporting data or Phase 0–5 implementation was modified, and
no refresh or Git command was run. Final consolidation used saved
evidence only, with no additional validation or database connection.
Only aggregate evidence was saved; patient-level identifiers were not
exposed. Provider-history, financial-interpretation and provisional
observation-endpoint limitations remain documented.

**Next:** Phase 7. Phases 7–10 remain pending; Phase 6 accuracy completion
does not claim completion of later performance work.


### Final completion - Phase 9 real monitoring and Phase 10 handover

Operational monitoring DDL and the 17-table structural validator passed. One original-sized success processed 698,172 records in 199,120 ms; controlled P0001 failure and advisory-lock skip passed independent persistence/rollback checks. Source before/after counts and ordered row checksums match. All four monitoring queries and fresh/stale/never-published fixtures executed successfully. Forty monitoring plus eight configuration tests passed. See results/monitoring/integration_summary.json and final_qa_summary.json.

Five deliverable groups are in submission/; the client memo PDF is one page. See submission/README.md and deliverable_manifest.md. Six accepted ADRs, Phase 8 documents and 447 protected source/evidence files remain unchanged. No benchmarks were repeated, source writes performed, or staging/commits/pushes made.

Remaining assessment gaps: the indexes-only scratch-copy comparison and complete clean-database replay are not evidenced. Numerical latency/freshness policy and clinical/accounting definitions need owner approval. No scheduler, automatic notification or interrupted-run reconciler is installed. The separately named roadmap was unavailable; the attached HealthTech Reporting Layer Lab Phase Plan was used. Full details: docs/project/final_quality_review.md.
