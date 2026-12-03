# ADR-005: Pre-compute All Four Required Reports Using Summary Tables

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Project owner

## Context

HealthTech requires four analytical reports that can be retrieved quickly during leadership meetings.

The Phase 2 performance measurements showed that the original clinical queries become increasingly expensive as data volumes grow.

At three times the default scale, diagnosis-procedure combinations required approximately 31.65 seconds and readmission calculations required approximately 33.52 seconds in median warm execution time.

Repeatedly executing these calculations at report-request time would consume computing resources and delay reporting.

## Decision

Pre-compute all four required reports during controlled refreshes and store their results in physical PostgreSQL summary tables.

Also pre-compute encounter-level readmission eligibility and outcome indicators to support validation and auditability.

## Alternatives considered

### Alternative A: Calculate reports directly from dimensional tables

- **How it would work:** Execute analytical joins and aggregations whenever a reporting user requests results.
- **Why it is attractive:** Requires fewer stored structures and always reflects the latest committed fact data.
- **Why rejected:** Repeated calculations may introduce unnecessary query latency and resource consumption.

### Alternative B: Use PostgreSQL materialized views

- **How it would work:** Store calculated query results in materialized views and refresh them periodically.
- **Why it is attractive:** PostgreSQL manages the stored query results and refresh operations.
- **Why rejected:** Ordinary refreshes may block readers, while concurrent refreshes introduce additional requirements and overhead. Physical summary tables provide more direct control over validation and coordinated publication.

### Alternative C: Pre-compute only the most expensive reports

- **How it would work:** Store diagnosis-procedure combinations and readmission summaries while calculating activity and revenue directly from the facts.
- **Why it is attractive:** Reduces the number of summary structures and refresh calculations.
- **Why rejected:** All four reports are frequently requested, and each showed measurable baseline latency. Pre-computing all four provides a consistent reporting and publication strategy.

## Consequences

- **What this buys:** Faster report retrieval, fewer repeated analytical computations and more predictable reporting-query workloads.

- **What this costs:** Additional storage, refresh processing, validation logic and responsibility for keeping summaries consistent with their underlying facts.

- **What it costs the client if I am wrong:** Refresh operations could consume excessive resources, delay data publication or provide stale results without delivering sufficient reporting benefits.

- **What would make me revisit this:** Benchmark evidence showing that particular summaries provide limited performance benefits, unacceptable refresh costs or new requirements demanding significantly fresher results.

## What this survives

The reporting summaries can remain relatively small even as detailed encounter, diagnosis, procedure and billing records increase.

The underlying dimensional model remains available for recalculation, validation and additional analytical requirements.

The design can accommodate future incremental refresh strategies without changing the declared foundational fact-table grains.

Actual reporting performance and refresh costs must be demonstrated through testing at the required dataset scales.
