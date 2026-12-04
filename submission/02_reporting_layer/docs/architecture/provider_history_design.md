# HealthTech Analytics — Provider History Design

**Status:** Accepted — Phase 3.6  
**Date:** 2026-12-03

## 1. Purpose

The reporting layer must preserve provider department assignment history so that historical reporting does not automatically attribute past encounters to a provider's current department.

The project adopts Slowly Changing Dimension Type 2 (SCD Type 2) to maintain provider department assignment versions from the beginning of reporting operations.

## 2. Historical Recoverability

The Phase 2 investigation established the following:

| Measurement                                      |   Count |
| ------------------------------------------------ | ------: |
| Total source encounters                          | 138,688 |
| Encounters without recorded departments          |  57,434 |
| Encounters with valid recorded departments       |  81,254 |
| Valid provider, date and department observations |  81,106 |
| Providers observed in multiple departments       |      29 |
| Ambiguous provider-day combinations              |      50 |

Historical department coverage is divided into two periods:

- **September 2024–June 2025:** Encounter department information is unavailable. Historical department assignments cannot be reconstructed from the supplied data.
- **July 2025–August 2026:** Encounter department observations are partially recoverable. However, they do not establish complete or exclusive provider assignment periods.

The encounter department identifies where an encounter was recorded. It does not necessarily establish the provider's formally assigned department.

The detailed evidence is documented in [provider_history_recoverability.md](../../../01_written_diagnosis/docs/architecture/provider_history_recoverability.md).

## 3. Adopted Historical Strategy

The reporting model will distinguish between:

- Recorded encounter departments.
- Observed provider department assignments.

Recorded encounter departments will remain available through `fact_encounter`.

Provider assignment versions will be maintained in `dim_provider`.

The project will not:

- Backfill missing historical departments using current provider assignments.
- Infer exclusive assignment periods from encounter observations.
- Backdate the first provider version to the provider's hiring date or earliest encounter.
- Invent effective dates for historical department changes.

Historical assignments that cannot be established will remain explicitly unknown.

## 4. Provider Dimension Structure

**Table:** `dim_provider`

**Grain:** One row per observed version of a provider's department assignment.

| Attribute       | Purpose                                        |
| --------------- | ---------------------------------------------- |
| provider_key    | Surrogate key identifying the provider version |
| provider_id     | Original source provider identifier            |
| full_name       | Recorded provider name                         |
| npi             | Recorded provider identifier                   |
| active          | Recorded active status                         |
| hired_at        | Recorded hiring date                           |
| department_id   | Observed department assignment                 |
| department_name | Department description                         |
| hospital_id     | Associated hospital identifier                 |
| hospital_name   | Hospital description                           |
| valid_from      | Beginning of observed version validity         |
| valid_to        | End of observed version validity               |
| is_current      | Current-version indicator                      |

Department and hospital information will be deliberately denormalized into the provider dimension.

The primary tracked Type 2 attribute is the provider's department assignment. Other descriptive attributes may be updated without creating additional assignment versions where appropriate. Their historical accuracy must not be assumed.

## 5. Version Validity

Provider versions will use half-open validity intervals:

`valid_from <= observation_time < valid_to`

The latest current version will have a NULL `valid_to`.

Validity boundaries will use timestamps to preserve the time at which assignment changes were observed.

These timestamps represent observed reporting-system history, not independently verified employment effective dates.

## 6. SCD Type 2 Loading Rules

### New provider

When a provider is first observed:

- Generate a new surrogate key.
- Store the observed department assignment.
- Set `valid_from` to the source snapshot observation time.
- Set `valid_to` to NULL.
- Set `is_current` to true.

### Unchanged assignment

When the provider's observed department remains unchanged:

- Retain the existing assignment version.
- Do not generate a new surrogate key or duplicate history record.

### Changed assignment

When a different department assignment is observed:

- Expire the previous version using the new snapshot observation time.
- Set its current-version indicator to false.
- Insert a new version with a new surrogate key.
- Set the new version's validity start to the same observation time.
- Mark the new version as current.

Expiration and insertion must occur within the same transaction.

Missing or unmatched department information must remain distinguishable from a confirmed department assignment.

## 7. Integrity and Concurrency Requirements

The physical implementation must enforce:

- Unique provider-version surrogate keys.
- At most one current version per provider.
- Non-overlapping assignment-version validity intervals.
- Consistency between validity boundaries and current-version indicators.
- Idempotent processing of unchanged snapshots.
- Atomic expiration and insertion of assignment versions.

A partial unique index will enforce the single-current-version rule.

Additional constraints and refresh transaction controls will protect historical consistency.

## 8. Encounter-to-Provider Mapping

Encounter facts will reference the appropriate provider version where the observed history supports an unambiguous association.

The original encounter provider identifier and recorded encounter department must remain traceable.

Encounters predating the first captured provider snapshot must not automatically reference the provider's current assignment.

Because source encounter dates do not contain times, an encounter occurring on a day when a department change is observed may have an ambiguous version association.

When the appropriate assignment cannot be established:

- Preserve the encounter.
- Preserve its recorded department information.
- Represent its historical provider assignment as unknown or unresolved.

Historical fact associations must not be automatically reassigned to a newer provider version during subsequent refreshes.

## 9. Validation Requirements

The implementation will be tested for:

- Initial provider-version creation.
- Unchanged assignment refreshes.
- Department changes.
- Repeated refresh idempotency.
- Single-current-version enforcement.
- Non-overlapping validity intervals.
- Historical encounter mapping.
- Missing historical assignments.
- Transaction rollback following refresh failures.
- Concurrent refresh protection.

Department changes will be simulated using isolated test data without modifying the original clinical database.

## 10. Limitations

The supplied clinical data does not support complete reconstruction of historical provider department assignments.

Periodic snapshots also cannot guarantee detection of every assignment change occurring between refreshes.

The reporting layer will therefore preserve observed assignment history rather than claim to provide a complete employment-history audit.

## 11. Implementation Boundary

This document establishes the accepted logical provider-history design.

Physical constraints, SCD Type 2 loading SQL and validation tests will be implemented during subsequent phases.

The original clinical database and its source records remain unchanged.
