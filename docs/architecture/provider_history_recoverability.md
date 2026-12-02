# Provider Department History Recoverability

## Conclusion and scope

The inspected source cannot establish a complete provider employment/department assignment history.

**Before 2025-07-01:** no encounter department observations exist in the available extract. **From 2025-07-01 through 2026-08-31:** dated encounter department observations are available, but they do not establish exact effective-from/effective-to assignment intervals or exclusive department membership.

This is a Phase 2 evidence assessment, not an implementation or reporting architecture decision. No history rows, inferred assignments, SCD tables or source corrections were created.

Source: original healthtech.clinical only. See the [SQL investigation](../../sql/03_data_quality/01_data_quality_investigation.sql), [aggregate evidence](../../results/data_quality/investigation.json), [validation](../../results/data_quality/validation.json) and [consolidated findings](../diagnosis/data_quality_findings.md).

## Available and missing evidence

- The supplied schema explicitly describes providers.department_id as CURRENT department only; the provider row has no effective dates, previous department or assignment-change timestamp. The extract's exact snapshot/as-of date is not independently recorded in those fields.
- The schema says encounter.department_id was introduced partway through the extract. Its measured start is 2025-07-01.
- Database inventory finds exactly the eight clinical user relations, with no additional history/audit table or view and no clinical user triggers visible to the database role.
- Local repository inventory, data/source, data/staging, logs, tests and submission contain no provider snapshot or audit files. Source contains one providers.csv extract; working/scaled copies are not historical snapshots. A Git history filename search for history/audit/snapshot/provider paths returned no paths.
- No external HR data, production audit logs, backups or deleted/out-of-scope artifacts were available. No claim is made that external history does not exist.

## Recoverability and confidence

Confidence below concerns what the inspected evidence supports, not proof that an encounter department equals an employment assignment.

| Period/population | Measured evidence | Recoverability | Confidence and limitation |
| --- | --- | --- | --- |
| Before 2024-09-01 | No encounter coverage in the supplied extract | Unrecoverable from inspected evidence | No assignment evidence; absence outside the extract cannot establish inactivity |
| 2024-09-01 to 2025-06-30 | 57,434 encounters, all department IDs NULL | Encounter department and provider assignment history unavailable | High confidence in measured missingness; no defensible assignment reconstruction |
| 2025-07-01 to 2026-08-31 | 81,254 encounters with valid department IDs | Recorded event department values available | High confidence in reference completeness; clinical/event meaning is unverified |
| Same later period, valid provider and date | 81,106 usable provider/date/department observations; all 318 providers represented | Partial historical event associations | Moderate confidence for observed event attribution; not complete assignment intervals |
| Later period, unmatched provider | 148 valid-department encounters cannot match a provider | Event department retained, provider linkage unreliable | Low confidence for provider history; reference problem must be resolved |
| After 2026-08-31 | No encounter observations | No encounter-based reconstruction | No evidence for subsequent assignment or continuing membership |

## Ambiguity and continuity

- **289 providers** have one observed department in the recoverable observation window. This establishes consistency of observed events, not that they never moved before, during or after that window.
- **29 providers** have multiple observed departments. Mobility, cross-department care or incorrect attribution are all possible; the source cannot choose among them.
- **4,354 provider-months** show one observed department; **98 provider-months** show more than one. All 318 providers have observations in each of the 14 later months.
- **50 provider-days**, involving **20 providers and 114 observations**, show more than one department on the same admission date. This prevents inferring a single exclusive assignment from day-level encounter observations, but is not proof of bad data.
- Historical/current department comparisons differ on **3,649 of 81,106 observations (4.50%)**. No direction of correction is justified.
- July and August 2026 have no observed current-department disagreements or multi-department provider-months. This is stronger consistency evidence for those months, not evidence of precise assignment start dates.
- Date-only records do not resolve within-day ordering. Gaps between care events do not establish continuous employment/assignment. First/last observed dates are observation bounds, not effective dates.

An isolated consistent provider-month offers at most moderate confidence for observed department association. Ambiguous months/days offer low confidence for an exclusive assignment. Complete historical assignment reconstruction remains unavailable without independent authoritative evidence.

## Monthly evidence

| Month | Encounters | NULL dept | Orphan dept | Valid dept | Valid dated provider facts | Comparable current dept | Different current dept |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 2024-09-01 | 5,523 | 5,523 | 0 | 0 | 0 | 0 | 0 |
| 2024-10-01 | 5,833 | 5,833 | 0 | 0 | 0 | 0 | 0 |
| 2024-11-01 | 5,624 | 5,624 | 0 | 0 | 0 | 0 | 0 |
| 2024-12-01 | 5,995 | 5,995 | 0 | 0 | 0 | 0 | 0 |
| 2025-01-01 | 5,930 | 5,930 | 0 | 0 | 0 | 0 | 0 |
| 2025-02-01 | 5,318 | 5,318 | 0 | 0 | 0 | 0 | 0 |
| 2025-03-01 | 5,837 | 5,837 | 0 | 0 | 0 | 0 | 0 |
| 2025-04-01 | 5,809 | 5,809 | 0 | 0 | 0 | 0 | 0 |
| 2025-05-01 | 5,847 | 5,847 | 0 | 0 | 0 | 0 | 0 |
| 2025-06-01 | 5,718 | 5,718 | 0 | 0 | 0 | 0 | 0 |
| 2025-07-01 | 5,842 | 0 | 0 | 5,842 | 5,830 | 5,830 | 504 |
| 2025-08-01 | 5,795 | 0 | 0 | 5,795 | 5,786 | 5,786 | 454 |
| 2025-09-01 | 5,598 | 0 | 0 | 5,598 | 5,585 | 5,585 | 416 |
| 2025-10-01 | 5,994 | 0 | 0 | 5,994 | 5,984 | 5,984 | 444 |
| 2025-11-01 | 5,755 | 0 | 0 | 5,755 | 5,741 | 5,741 | 375 |
| 2025-12-01 | 5,894 | 0 | 0 | 5,894 | 5,885 | 5,885 | 351 |
| 2026-01-01 | 5,918 | 0 | 0 | 5,918 | 5,911 | 5,911 | 333 |
| 2026-02-01 | 5,286 | 0 | 0 | 5,286 | 5,278 | 5,278 | 231 |
| 2026-03-01 | 5,929 | 0 | 0 | 5,929 | 5,920 | 5,920 | 215 |
| 2026-04-01 | 5,709 | 0 | 0 | 5,709 | 5,697 | 5,697 | 181 |
| 2026-05-01 | 6,055 | 0 | 0 | 6,055 | 6,044 | 6,044 | 124 |
| 2026-06-01 | 5,710 | 0 | 0 | 5,710 | 5,699 | 5,699 | 21 |
| 2026-07-01 | 5,939 | 0 | 0 | 5,939 | 5,922 | 5,922 | 0 |
| 2026-08-01 | 5,830 | 0 | 0 | 5,830 | 5,824 | 5,824 | 0 |

| Month | Provider-months | Single observed dept | Multiple observed depts | Encounter facts |
| --- | --- | --- | --- | --- |
| 2025-07-01 | 318 | 310 | 8 | 5,830 |
| 2025-08-01 | 318 | 304 | 14 | 5,786 |
| 2025-09-01 | 318 | 308 | 10 | 5,585 |
| 2025-10-01 | 318 | 307 | 11 | 5,984 |
| 2025-11-01 | 318 | 312 | 6 | 5,741 |
| 2025-12-01 | 318 | 309 | 9 | 5,885 |
| 2026-01-01 | 318 | 308 | 10 | 5,911 |
| 2026-02-01 | 318 | 309 | 9 | 5,278 |
| 2026-03-01 | 318 | 310 | 8 | 5,920 |
| 2026-04-01 | 318 | 314 | 4 | 5,697 |
| 2026-05-01 | 318 | 312 | 6 | 6,044 |
| 2026-06-01 | 318 | 315 | 3 | 5,699 |
| 2026-07-01 | 318 | 318 | 0 | 5,922 |
| 2026-08-01 | 318 | 318 | 0 | 5,824 |

## What can and cannot be concluded

The evidence supports retaining recorded encounter department observations and describing their coverage/ambiguity. It does not support backfilling early encounters with providers.department_id, silently carrying observations across gaps, selecting one department on conflicting days, or asserting exact assignment-change dates.

The current provider department is a source snapshot attribute. Without an as-of timestamp/history, it cannot establish every provider's assignment throughout the admission window. Similarly, historical event/current differences are not automatically incorrect assignments.

The evidence assessment is complete. Business interpretation and any external history acquisition require review; no Phase 3 design was started.

