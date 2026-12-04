# ADR-003: Use Separate Diagnosis and Procedure Bridge Tables

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Project owner

## Context

HealthTech requires network-wide reporting of common diagnosis-procedure combinations.

A clinical encounter can contain multiple diagnoses and multiple procedures. The accepted encounter fact grain is one row per encounter.

Joining all associated diagnosis, procedure and billing records directly can multiply rows and produce incorrect encounter counts and financial totals.

The Phase 2 investigation identified 237,018 raw diagnosis-procedure joined occurrences compared with 235,126 distinct encounter-code pair occurrences.

The reporting model therefore requires a controlled representation of these many-to-many relationships.

## Decision

Create separate encounter-diagnosis and encounter-procedure bridge tables, each containing one row per distinct encounter-code association. Use composite primary keys to enforce uniqueness and derive diagnosis-procedure combinations through the shared encounter relationship.

## Alternatives considered

### Alternative A: Store only the primary diagnosis and one procedure

- **How it would work:** Store selected diagnosis and procedure keys directly in the encounter fact table.
- **Why it is attractive:** Simplifies the reporting structure and reduces joins.
- **Why rejected:** Discards additional diagnoses and procedures, preventing complete combination reporting.

### Alternative B: Change the encounter fact grain

- **How it would work:** Create multiple encounter fact rows representing individual diagnosis or diagnosis-procedure associations.
- **Why it is attractive:** Makes diagnosis-procedure relationships directly accessible.
- **Why rejected:** Violates the accepted encounter grain and creates risks of duplicated encounter counts and financial measures.

### Alternative C: Store a combined diagnosis-procedure bridge

- **How it would work:** Store one row per distinct encounter-diagnosis-procedure combination.
- **Why it is attractive:** Simplifies the required combination query and avoids pairing the associations at report-request time.
- **Why rejected:** Increases storage requirements as the number of diagnoses and procedures per encounter grows. It also does not naturally preserve independent diagnosis-only or procedure-only associations.

## Consequences

- **What this buys:** Preservation of independent clinical code associations, enforcement of unique encounter-code relationships, protection of the encounter fact grain and flexibility for future reporting.

- **What this costs:** Additional bridge tables, ETL transformations and joins when calculating diagnosis-procedure combinations. Individual occurrence-level details are not represented in the bridge grain.

- **What it costs the client if I am wrong:** Inefficient bridge joins could increase reporting latency and resource consumption. Incorrect association mapping could also produce misleading diagnosis-procedure frequencies.

- **What would make me revisit this:** Benchmark evidence showing unacceptable combination-report latency, or new requirements requiring individual diagnosis and procedure occurrences or explicitly established treatment relationships.

## What this survives

The design supports increasing numbers of diagnoses and procedures per encounter without changing the encounter fact grain.

Independent associations can grow without requiring every possible diagnosis-procedure pair to be stored permanently.

If combination calculations become expensive, pre-computed reporting structures can be introduced without replacing the underlying bridges.

The design also preserves the separation between clinical associations and financial measurements, reducing the risk of duplicated totals as reporting requirements expand.
