# ADR-002: Use Separate Encounter and Billing Fact Tables

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Project owner

## Context

HealthTech requires four analytical reports covering encounter activity, diagnosis-procedure combinations, readmission rates and monthly specialty revenue.

These reporting requirements involve different business processes and different levels of detail.

An encounter can have multiple diagnoses, procedures and billing records.

Using one fact table without carefully controlling its grain could multiply encounter counts and financial measures when these relationships are joined.

The reporting architecture therefore requires clearly defined fact-table grains.

## Decision

Create two separate fact tables:

- `fact_encounter`, with one row per unique clinical encounter.
- `fact_billing`, with one row per unique billing record.

Use separate encounter-diagnosis and encounter-procedure bridge structures to support diagnosis-procedure combination reporting.

## Alternatives considered

### Alternative A: One encounter-grain fact table containing billing totals

- **How it would work:** Store one row per encounter and aggregate all associated billing records into that row.
- **Why it is attractive:** Simpler reporting structure with fewer fact tables.
- **Why rejected:** Individual billing records would lose their independent representation. It would also make it harder to preserve missing financial amounts and investigate individual transactions.

### Alternative B: One billing-grain fact table for all reporting

- **How it would work:** Store one row per billing record and repeat encounter-related information for every associated billing record.
- **Why it is attractive:** Financial reporting would be straightforward.
- **Why rejected:** Encounters with multiple billing records would appear multiple times, potentially inflating encounter and patient counts.

### Alternative C: One mixed-grain fact table

- **How it would work:** Combine encounter-level, billing-level and diagnosis-procedure-level records within one reporting structure.
- **Why it is attractive:** A single structure could appear to simplify reporting.
- **Why rejected:** Different row meanings would make measures difficult to interpret and create significant risks of double-counting.

### Alternative D: Separate encounter and billing facts (selected)

- **How it would work:** Maintain one encounter-grain fact table and one billing-grain fact table, with separate diagnosis and procedure association structures.
- **Why it is attractive:** Each business process retains its correct level of detail. Encounter counts and financial amounts can be calculated independently.
- **Why selected:** This approach supports all four reporting requirements while minimizing the risk of duplicated measures.

## Consequences

- **What this buys:** Correctly defined fact-table grains, preservation of individual billing records, more reliable encounter counts and safer analytical joins.

- **What this costs:** Additional tables, ETL logic and joins. Shared dimensions will also need to be designed consistently across the fact tables.

- **What it costs the client if I am wrong:** The additional structures could introduce unnecessary complexity and maintenance overhead if the reporting requirements do not justify separate fact tables.

- **What would make me revisit this:** Evidence that the reporting requirements or source relationships have changed significantly, or that the proposed structures introduce unacceptable complexity or fail to support the required reporting questions.

## What this survives

The design allows encounter and billing data to grow independently without changing their declared grains.

Additional reporting requirements can be supported through new fact tables or summary structures without redefining the existing encounter and billing facts.

The separation also allows reporting queries to aggregate encounter activity and financial measures independently, reducing the risk of incorrect totals when diagnosis and procedure relationships are involved.
