# Leadership reporting: recommendation and handover

**To:** Dr. Efua Mensah, Director of Clinical Informatics, HealthTech Analytics  
**Date:** 4 December 2026

**Keep the separate reporting layer and assign an owner to review refresh status and data age before leadership meetings.** The four reports now use prepared results, with substantially lower measured query times. Agree an acceptable response time and maximum data age before treating this as an operational service commitment.

Previously, leadership questions repeatedly combined large clinical tables, competing with care-recording work and risking duplicated counts when encounters had several diagnoses, procedures or bills. The new layer keeps encounters and bills separate, preserves their relationships and prepares four reports: monthly specialty activity and patient counts, common diagnosis-procedure combinations, specialty readmissions, and monthly charges and recorded payments.

Tests used the generator's default factor 4 and three times that default, factor 12. At factor 12, recorded median warm query times changed as follows:

- Activity: **13.505 seconds to 4.119 milliseconds**.
- Diagnosis-procedure combinations: **31.653 seconds to 3.233 milliseconds**.
- Readmissions: **33.520 seconds to 0.611 milliseconds**.
- Monthly revenue: **6.554 seconds to 1.836 milliseconds**.

These are measured database-query times, rounded from saved results, not complete screen response times or an agreed service target. No competing NoSQL product was benchmarked. Speed comes principally from reading prepared summaries rather than repeating large calculations.

The highest-priority issues remain missing parent records, uncertain identity/duplicate candidates and unclear financial status meanings. All 311 unattributable bills are retained; negative charges and repeated records are not automatically treated as errors. The reported 24.55% readmission rate follows the project's 30-day rules, but planned returns, transfers and incomplete outside-network information prevent treating it as a certified penalty measure. Charges and payments are separate recorded amounts, not an approved accounting definition of revenue.

Recorded encounter departments are recoverable from July 2025 onward, with high confidence in the stored references. They do not establish complete provider assignment periods; ambiguous observations reduce confidence in exclusive assignments. Earlier assignment history cannot be reconstructed reliably. The layer preserves observed changes going forward without inventing historical dates.

The documented refresh is daily at 02:00 UTC, subject to confirming a suitable operating window. A controlled original-sized refresh processed **698,172 source records in 199.120 seconds**. New monitoring records outcomes, progress and data age. Real success, deliberately failed and lock-held skipped tests passed; failure retained the previous reports and publication timestamp. Before/after aggregate checksums confirm the clinical source was unchanged.

This benefit costs storage, refresh processing, maintenance and an owner to investigate failures. The databases still share resources. There is no installed scheduler, automatic notification or automatic recovery of interrupted jobs. The indexes-only alternative and full clean-environment reproduction remain unverified. Next, nominate the owner, agree response/freshness limits, review clinical and financial definitions, and obtain authoritative historical assignments where available.

*Evidence: saved Phase 6 validation, Phase 7 performance report and Phase 9 monitoring integration summary. Detailed references and limitations are in the submission README.*
