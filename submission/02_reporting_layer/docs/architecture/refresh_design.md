# HealthTech Analytics — Pre-computation and Refresh Design

**Status:** Accepted — Phase 3.7  
**Date:** 2026-12-03

## 1. Purpose

The reporting layer must provide fast responses to the four business reporting questions while maintaining consistent results and minimizing interference with clinical operations.

The adopted approach combines pre-computed reporting summaries, controlled scheduled refreshes, transactional publication and concurrency protection.

## 2. Pre-computed Reporting Structures

All four required reports will use physical summary tables populated during the reporting refresh process.

| Summary table                  | Declared grain                              | Stored measures                                                     |
| ------------------------------ | ------------------------------------------- | ------------------------------------------------------------------- |
| agg_monthly_specialty_activity | One row per month, specialty and visit type | Encounter count, distinct verified patient count                    |
| agg_diagnosis_procedure        | One row per diagnosis-procedure code pair   | Distinct encounter count                                            |
| agg_specialty_readmission      | One row per specialty                       | Eligible discharge count, readmitted discharge count                |
| agg_monthly_specialty_revenue  | One row per billing month and specialty     | Billing record count, total billed charges, total recorded payments |

The summary tables are derived reporting structures and do not replace the underlying fact tables, dimensions or bridges.

Readmission eligibility and outcome indicators will also be pre-computed at the encounter grain to support validation and auditability.

## 3. Evidence Supporting Pre-computation

Phase 2 recorded the following median warm query execution times against the clinical schema.

| Report                           | Default scale (4x) | Three times default scale (12x) |
| -------------------------------- | -----------------: | ------------------------------: |
| Specialty activity               |       3,564.370 ms |                   13,505.108 ms |
| Diagnosis-procedure combinations |       9,805.943 ms |                   31,652.584 ms |
| Readmission rates                |       5,423.356 ms |                   33,520.093 ms |
| Monthly specialty revenue        |       3,101.410 ms |                    6,553.990 ms |

Pre-computation moves repeated analytical calculations from report-request time to the controlled refresh process.

Actual performance improvements will be established through benchmarking during Phase 7.

## 4. Aggregation Rules

The summary calculations must follow the adopted business rules.

- Encounter counts must preserve the encounter fact grain.
- Distinct patient counts must include only verified patient identifiers.
- Distinct patient counts must not be summed across reporting groups to calculate broader distinct patient totals.
- Diagnosis-procedure combinations must count each distinct encounter-code pair once.
- Readmission rates must be calculated using the eligible discharge and readmitted discharge counts.
- Readmission percentages must not be averaged to calculate broader rates.
- Billing measures must remain independent of diagnosis and procedure bridges.
- Missing or unmatched specialty relationships must remain visible.
- Missing financial amounts must not automatically be converted to zero.

## 5. Summary Storage Strategy

Physical PostgreSQL summary tables are selected instead of regular views or materialized views.

Regular views would repeat the underlying computations whenever queried.

Materialized views provide stored results but introduce refresh-specific considerations, including reader blocking during ordinary refreshes and unique-index requirements for concurrent refreshes.

Physical summary tables provide direct control over calculation, validation, loading and transactional publication across all four reports.

The trade-off is additional ETL implementation and maintenance responsibility.

## 6. Refresh Schedule

| Setting                 | Adopted approach                      |
| ----------------------- | ------------------------------------- |
| Frequency               | Daily                                 |
| Scheduled start         | 02:00 Ghana time (UTC)                |
| Target refresh interval | 24 hours                              |
| Manual refresh          | Supported                             |
| Extraction strategy     | Full consistent source snapshot       |
| Publication strategy    | Single reporting database transaction |

The scheduled time is an engineering assumption intended to reduce interference with clinical workloads. It is not a verified HealthTech off-peak period.

The schedule may be revised based on measured refresh duration, workload patterns and reporting freshness requirements.

The reporting layer must expose its last successful refresh timestamp.

A failed refresh may cause data to become older than the target refresh interval.

## 7. Extraction and Loading Strategy

The ETL process will extract source data using a consistent, read-only PostgreSQL snapshot.

Full extraction is selected initially because the supplied clinical schema does not provide reliable change-tracking timestamps across all source tables.

An incremental strategy relying only on increasing identifiers or event dates could miss updates to existing encounters, payments and provider assignments.

The refresh will:

1. Acquire the reporting refresh lock.
2. Extract a consistent source snapshot using a read-only transaction.
3. Insert or update ordinary dimensions while preserving established surrogate keys.
4. Maintain provider department history using SCD Type 2.
5. Synchronize encounter and billing facts.
6. Synchronize diagnosis and procedure bridges.
7. Calculate encounter-level readmission eligibility and outcomes.
8. Rebuild the four reporting summaries.
9. Execute reconciliation and integrity checks.
10. Publish the reporting changes through a successful transaction commit.

Accumulated provider history must not be deleted during full refreshes.

Repeated refreshes with unchanged source data must not duplicate records or create unnecessary provider versions.

## 8. Concurrency Protection

The refresh process will use a transaction-level PostgreSQL advisory lock acquired through a non-blocking lock attempt.

The lock will be acquired on the reporting database before source extraction begins.

Every scheduled and manual refresh must use the same designated lock identifier and locking protocol.

If the lock is available, the refresh proceeds.

If the lock is already held, the second refresh exits without modifying reporting data and records a skipped execution.

The reporting connection and transaction holding the lock must remain active throughout the refresh.

The lock is released automatically when the reporting transaction commits or rolls back.

Advisory locking coordinates cooperating refresh processes. It does not independently prevent unauthorized database writers or processes that bypass the locking protocol.

## 9. Transactional Publication and Reader Availability

Changes to reporting dimensions, facts, bridges, provider history and summaries will be published through a single reporting database transaction.

Summary tables will be rebuilt using transactional DELETE and INSERT operations rather than TRUNCATE.

Ordinary reporting queries will continue reading previously committed data while the refresh is in progress.

After a successful commit, subsequent queries can access the newly published results.

If a consumer requires several queries to use exactly the same reporting snapshot, those queries must run within an appropriate consistent read transaction.

Transactional publication prevents partially refreshed reporting results from becoming visible, but it does not eliminate shared CPU, memory or disk contention.

## 10. Refresh Failure Handling

If extraction, transformation, loading or validation fails:

- Roll back the reporting transaction.
- Preserve the previously committed reporting data and provider history.
- Release the transaction-level advisory lock.
- Record the failure without including sensitive clinical information.
- Allow a subsequent refresh to retry safely.

Failure and skipped-run records must be persisted outside the rolled-back transaction.

The successful-refresh timestamp and publication metadata must be updated atomically with the published reporting data.

Detailed refresh monitoring and stale-data detection will be implemented as the project's additional improvement.

## 11. Refresh Workflow

```mermaid
flowchart TD
    A[Start scheduled or manual refresh] --> B{Acquire advisory lock}
    B -->|Unavailable| C[Record skipped execution]
    B -->|Acquired| D[Extract consistent read-only source snapshot]
    D --> E[Update dimensions and provider history]
    E --> F[Synchronize facts and bridges]
    F --> G[Calculate readmission outcomes]
    G --> H[Rebuild four reporting summaries]
    H --> I{Validation successful?}
    I -->|Yes| J[Commit reporting data and publication metadata]
    I -->|No| K[Rollback reporting changes]
    J --> L[Release lock and record success]
    K --> M[Release lock and record failure]
```

Errors at any stage must also trigger the appropriate rollback and failure-handling process.

## 12. Validation Requirements

The implementation must demonstrate:

- Correct summary results against the adopted business rules.
- Reconciliation of encounter and billing totals.
- Correct distinct patient and diagnosis-procedure counts.
- Correct readmission eligibility and outcomes.
- Preservation of provider assignment history.
- Repeat-refresh idempotency.
- Rejection of overlapping refresh jobs.
- Preservation of previously committed results after refresh failure.
- Reporting availability during refresh.
- Reproducible performance measurements at both required dataset scales.

## 13. Trade-offs and Limitations

Pre-computation increases storage requirements and refresh processing costs in exchange for faster report retrieval.

Full refreshes can consume significant computing resources as the dataset grows.

The separate reporting database provides logical separation but continues sharing physical resources with the clinical database.

Periodic snapshots may miss provider assignment changes between refreshes.

The selected strategy will be evaluated using actual measurements rather than assumed performance guarantees.

## 14. Implementation Boundary

**Current implementation addendum (2026-12-04):** The core refresh is implemented. Phase 9 adds independently committed execution history without changing the source snapshot, publication transaction or advisory lock. See [refresh_monitoring.md](../../../05_additional_improvement/docs/design_notes/refresh_monitoring.md) and [saved monitoring execution evidence](../../../05_additional_improvement/results/monitoring/). The remainder of this section preserves the original Phase 3 design boundary; it is not a statement that implementation is still pending. No scheduler or automated notification is installed.

This document establishes the accepted logical pre-computation and refresh design.

Physical tables, refresh scripts, concurrency controls and monitoring behavior will be implemented and tested during subsequent project phases.

The original clinical database and source records remain unchanged.
