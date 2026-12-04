# HealthTech Analytics - Final DE04 submission

Prepared 2026-12-04. This package contains five reviewed deliverable groups, not the entire working project. No credentials, raw clinical CSVs or database dumps are included. The existing local project remains the executable working baseline.

## Reading order

1. [Written diagnosis](01_written_diagnosis/README.md): original report answers, risk-ranked findings, detection evidence, normalization and historical recoverability.
2. [Working reporting layer](02_reporting_layer/README.md): architecture/ERDs, DDL, refresh and transformations, four report queries, results, reconciliation and saved performance evidence.
3. [Decision notes](03_decision_notes/README.md): exactly six accepted ADRs; NoSQL/CAP evaluation and PostgreSQL recommendation.
4. [One-page client memo](04_client_memo/docs/memos/client_memo.pdf): recommendation, performance, findings, monitoring and next steps in business language.
5. [Additional improvement](05_additional_improvement/README.md): persistent refresh monitoring, queries, isolated tests and actual success/failure/skip/freshness evidence.

## Scale and evidence

Generator default is factor 4; three times default is factor 12. Original-sized report CSVs are labelled separately. Cold timings, all warm samples, median warm timings and all 16 original/reporting plans are saved. No Phase 7 benchmarks were repeated. The four required reports reconcile under the adopted patient, unknown-member, readmission and financial rules.

## Tests actually executed in final completion

- Additive monitoring DDL and operational catalog validation: PASS (17 tables, 98 columns, 58 constraints, 19 explicit indexes).
- 48 isolated unit/configuration tests: PASS; no failures/errors.
- Original-sized successful refresh: PASS; 698,172 verified source records, 199,120 ms.
- Controlled PostgreSQL P0001 failure before commit: PASS; history survived rollback; prior table fingerprints and publication metadata unchanged.
- Lock-held skipped refresh: PASS; no source connection, unchanged publication, zero exit code.
- All four monitoring SQL files: executed successfully. Fresh/stale/never-published fixtures: PASS, using read-only synthetic inputs, with demonstration thresholds rather than an invented SLA.
- Source before/after aggregate counts and ordered row checksums: unchanged. All source connections were read-only.
- One-page memo PDF: rendered and inspected. Core schema validator and ERD column inventory cover actual deployed objects.

## Operation and reproduction

Use the preserved working project and its private local environment settings. The reporting refresh is scripts/refresh_reporting.py in group 02; its SQL staging/transformation paths are preserved. The original 16 reporting tables plus monitoring table must exist before running it. DDL 09 is additive and deliberately rejects an existing conflicting table; validator 08 runs after installation. Monitoring query commands and owner responsibilities are in the improvement document. No scheduler, automatic notification or automatic interrupted-run reconciliation is installed. Never run supplied destructive source setup/load scripts on the existing database.

Submission copies have internal links adjusted; unchanged originals and full supporting artifacts remain in the working project. External assignment files and unselected historical artifacts are named as references rather than shipped as broken links. This package deliberately excludes clinical inputs; a full fresh-environment replay needs an approved source-data and disposable-environment arrangement.

## Explicit outstanding items

The roadmap's indexes-only scratch-copy experiment and full clean-database pipeline reproduction were not completed; no results are invented. A numerical latency budget, off-peak window, recovery/concurrency targets, authoritative historical provider assignments and formal clinical/accounting definitions remain unconfirmed. Historical assignment gaps and nullable/overlap enforcement limits are disclosed. The specifically named roadmap file was unavailable; the attached HealthTech Reporting Layer Lab Phase Plan was read instead. The final quality review distinguishes deliverable readiness from unconditional assessment closure.

See deliverable_manifest.md for every exact local artifact path, and submission_manifest.json for source-to-copy mapping and SHA-256 hashes. No staging, commit, push or remote fetch was performed.
