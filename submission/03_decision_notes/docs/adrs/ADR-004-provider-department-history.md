# ADR-004: Preserve Observed Provider Department History Using SCD Type 2

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Project owner

## Context

HealthTech's clinical provider table stores only current department assignments. Consequently, historical reports may incorrectly attribute past encounters to a provider's current department.

The lab brief requires provider department history to be maintained going forward and an evidence-based assessment of historical recoverability.

The Phase 2 investigation identified 57,434 encounters without recorded departments and 81,106 valid provider, date and department observations. Multiple departments were observed for 29 providers, including 50 ambiguous provider-day combinations.

These observations do not establish complete historical department assignment periods.

## Decision

Implement SCD Type 2 in `dim_provider` to preserve observed provider department assignment versions from the first captured snapshot onward.

Retain recorded encounter departments separately and represent unsupported historical assignments as unknown rather than inferring historical periods from current provider information.

## Alternatives considered

### Alternative A: SCD Type 0

- **How it would work:** Retain the first captured provider department assignment without recording subsequent changes.
- **Why it is attractive:** Simple implementation with minimal storage and maintenance requirements.
- **Why rejected:** Subsequent department changes would not be represented, preventing accurate ongoing assignment-history tracking.

### Alternative B: SCD Type 1

- **How it would work:** Overwrite the existing provider department whenever a change occurs.
- **Why it is attractive:** Simple loading logic with one record per provider.
- **Why rejected:** Previous department assignments would be lost, reproducing the existing clinical system's historical limitation.

### Alternative C: Reconstruct historical assignment periods from encounter observations

- **How it would work:** Infer provider department assignment intervals using historical encounter departments and dates.
- **Why it is attractive:** Could provide more extensive apparent historical coverage.
- **Why rejected:** Encounter department observations do not establish exclusive or continuous provider assignments. Missing periods and ambiguous observations would require unsupported assumptions.

## Consequences

- **What this buys:** Preservation of observed department changes, stable historical provider versions, explicit representation of uncertainty and improved support for compliance-related reporting.

- **What this costs:** Additional dimension rows, surrogate-key management, temporal lookup logic, transaction controls and historical validation requirements.

- **What it costs the client if I am wrong:** Incorrect version boundaries or assignment mappings could produce misleading historical reports and undermine confidence in compliance-related information.

- **What would make me revisit this:** Availability of authoritative employment records, department assignment effective dates, audit logs or a reliable change-data feed. These could support more complete historical reconstruction and more accurate effective-date tracking.

## What this survives

The design supports repeated department changes without overwriting previously observed assignment versions.

It preserves historical records as provider data grows and allows future authoritative history to be incorporated through a controlled reconciliation process.

The design remains honest about missing historical information and does not depend on assumptions that current assignments were historically valid.

Periodic snapshots may miss changes between observations. The resulting history must therefore be interpreted as observed assignment history rather than a complete employment audit.
