# DE04 – Sample Dataset Baseline

## 1. Purpose

This document records the initial PostgreSQL environment,
sample dataset row counts and storage measurements before
data scaling, reporting model development and performance
optimization.

These measurements will serve as a baseline for subsequent
comparisons throughout the lab.

## 2. Database Environment

| Configuration            | Value            |
| ------------------------ | ---------------- |
| Database engine          | PostgreSQL       |
| PostgreSQL version       | 16.15            |
| Deployment               | Docker           |
| Container name           | healthtech_de04  |
| Database name            | healthtech       |
| Source schema            | clinical         |
| Database user            | healthtech_admin |
| Host address             | 127.0.0.1        |
| Host port                | 5434             |
| Container port           | 5432             |
| CPU limit                | 1 CPU            |
| Memory limit             | 1 GiB            |
| PostgreSQL configuration | Default          |
| Measurement date         | 2026-12-01       |

The PostgreSQL version, database connection, CPU limit and
memory limit were verified through PostgreSQL and Docker
commands.

No PostgreSQL performance tuning was applied.

## 3. Data Preparation and Loading

- All eight original CSV files were retained in data/source/.
- Working copies were placed in data/ to match the relative
  file paths required by the supplied load.sql script.
- SHA256 hashes were used to verify that the working copies
  matched the original files.
- The CSV and SQL directories were mounted inside the Docker
  container with read-only access.
- The supplied schema.sql and load.sql scripts were executed
  without modification.
- The target database was verified before executing schema.sql.
- All eight clinical tables were successfully created and
  populated.
- Database statistics were collected using ANALYZE as part
  of the supplied loading script.

## 4. Sample Dataset Row Counts

| Table       |   Row Count |
| ----------- | ----------: |
| specialties |          12 |
| departments |          33 |
| providers   |         318 |
| patients    |      40,520 |
| encounters  |     138,688 |
| diagnoses   |     255,612 |
| procedures  |     126,377 |
| billing     |     136,612 |
| **Total**   | **698,172** |

## 5. Database Storage Size

The total database size was measured using pg_database_size().

| Metric                             |      Value |
| ---------------------------------- | ---------: |
| Database size in bytes             | 91,946,007 |
| Database size (PostgreSQL display) |      88 MB |

The database size includes table storage, indexes, system
catalogs and other database-level storage overhead.

## 6. Individual Table Storage

| Table       | Table Size | Index Size | Total Size |
| ----------- | ---------: | ---------: | ---------: |
| diagnoses   |      22 MB |   7,976 kB |      30 MB |
| encounters  |      12 MB |   4,096 kB |      16 MB |
| procedures  |      12 MB |   3,976 kB |      16 MB |
| billing     |      10 MB |   4,208 kB |      14 MB |
| patients    |   3,240 kB |     904 kB |   4,144 kB |
| providers   |      56 kB |      16 kB |      72 kB |
| specialties |      16 kB |      16 kB |      32 kB |
| departments |      16 kB |      16 kB |      32 kB |

Table storage was measured using:

- pg_table_size()
- pg_indexes_size()
- pg_total_relation_size()

The displayed sizes are rounded by PostgreSQL.

## 7. Observations

- The sample dataset contains 698,172 records across eight
  clinical tables.

- Diagnoses is the largest table by both row count and
  storage size, containing 255,612 records and occupying
  approximately 30 MB including indexes.

- Specialties is the smallest table by row count, containing
  only 12 records.

- Encounters, diagnoses, procedures and billing account for
  approximately 94% of the total records. These tables are
  expected to contribute significantly to storage growth
  during data scaling.

- Procedures contains fewer records than billing but
  occupies more storage. This demonstrates that row count
  alone does not determine table storage requirements.

- Existing indexes occupy approximately 21 MB of storage,
  demonstrating that indexes have a storage cost even
  before additional indexes are introduced.

- All eight clinical tables contain records. However,
  successful data loading does not establish that the
  dataset is free of data quality or integrity issues.

## 8. Data Protection

- Original CSV files and supplied SQL scripts were not
  modified.
- Read-only bind mounts prevent the container from writing
  to the mounted CSV and SQL directories.
- Database credentials are stored in a local .env file.
- Gitignore rules were configured to exclude credentials
  and clinical CSV files.
- Only aggregate row counts, storage measurements and
  environment configuration were used during documentation.
- No patient-level records were shared with external AI
  tools.

## 9. Baseline Status

The sample dataset has been successfully loaded and its
initial storage footprint recorded.

No data scaling, reporting model development, additional
index creation or performance optimization has been
performed at this stage.

The recorded measurements will serve as the reference
point for subsequent stages of the lab.
