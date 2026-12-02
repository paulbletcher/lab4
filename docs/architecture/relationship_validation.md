# Relationship Validation Results

## Relationship 1 — Patients → Encounters

**Connecting columns:** `patients.patient_id` → `encounters.patient_id`

### Validation Results

| Measurement          |  Result |
| -------------------- | ------: |
| Total encounters     | 138,688 |
| Valid references     | 138,593 |
| NULL references      |       0 |
| Orphaned references  |      95 |
| Valid reference rate |  99.93% |

### Finding

95 encounters contain patient identifiers that do not exist in the patients table. Although every encounter has a recorded patient identifier, referential integrity is incomplete.

### Reporting implication

These orphaned references could affect distinct patient counts and readmission calculations.

**Status:** Validated — integrity issue identified.

## Relationship 2 — Specialties → Encounters

**Connecting columns:** `specialties.specialty_id` → `encounters.specialty_id`

### Validation Results

| Measurement          |  Result |
| -------------------- | ------: |
| Total encounters     | 138,688 |
| Valid references     | 138,688 |
| NULL references      |       0 |
| Orphaned references  |       0 |
| Valid reference rate |    100% |

### Finding

All 138,688 encounters contain specialty identifiers that match existing records in the specialties table. No missing or orphaned specialty references were identified.

### Reporting implication

The relationship provides complete referential coverage for specialty-based encounter reporting. However, the validation does not establish whether the assigned specialty is clinically or historically correct.

**Status:** Validated — no referential integrity issues identified.

## Relationship 3 — Encounters → Diagnoses

**Connecting columns:** `encounters.encounter_id` → `diagnoses.encounter_id`

### Validation Results

| Measurement          |   Result |
| -------------------- | -------: |
| Total diagnoses      |  255,612 |
| Valid references     |  255,612 |
| NULL references      |        0 |
| Orphaned references  |        0 |
| Valid reference rate |  100.00% |

### Finding

All 255,612 diagnoses contain encounter identifiers that match existing records in the encounters table. No missing (NULL) or orphaned encounter references were identified.

### Reporting implication

The relationship provides complete referential coverage for linking diagnoses to encounters in diagnosis-procedure combination reporting. This does not establish whether diagnosis codes are correct or whether each encounter has a procedure. Multiple diagnoses and procedures per encounter can still multiply joined rows, so each encounter should be counted once per diagnosis-procedure combination.

**Status:** Validated — no referential integrity issues identified.

## Relationship 4 — Encounters → Procedures

**Connecting columns:** `encounters.encounter_id` → `procedures.encounter_id`

### Validation Results

| Measurement          |   Result |
| -------------------- | -------: |
| Total procedures     |  126,377 |
| Valid references     |  126,377 |
| NULL references      |        0 |
| Orphaned references  |        0 |
| Valid reference rate |  100.00% |

### Finding

All 126,377 procedures contain encounter identifiers that match existing records in the encounters table. No missing (NULL) or orphaned encounter references were identified.

### Reporting implication

The relationship provides complete referential coverage for linking procedures to encounters in diagnosis-procedure combination reporting. This does not establish whether procedure codes are correct or whether each encounter has a diagnosis. Shared encounter references support co-occurrence analysis but do not establish that a procedure treated a particular diagnosis. Each encounter should be counted once per diagnosis-procedure combination to avoid inflated counts.

**Status:** Validated — no referential integrity issues identified.

## Relationship 5 — Encounters → Billing

**Connecting columns:** `encounters.encounter_id` → `billing.encounter_id`

### Validation Results

| Measurement           |   Result |
| --------------------- | -------: |
| Total billing records |  136,612 |
| Valid references      |  136,301 |
| NULL references       |        0 |
| Orphaned references   |      311 |
| Valid reference rate  |   99.77% |

### Finding

311 billing records contain encounter identifiers that do not exist in the encounters table. There are no missing (NULL) encounter identifiers, but these non-NULL orphaned references mean referential integrity is incomplete. The remaining 136,301 billing records reference existing encounters.

### Reporting implication

The 311 orphaned billing records cannot be attributed to a specialty through the encounters table. An inner join would exclude them from monthly revenue by specialty, potentially understating billed charges or recorded payments. This check counts affected records; it does not quantify their financial amounts. Valid references alone do not establish billing multiplicity or prevent financial amounts from being duplicated by later joins.

**Status:** Validated — integrity issue identified.
