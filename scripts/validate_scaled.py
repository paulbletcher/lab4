import csv
import hashlib
from pathlib import Path

SOURCE_DIR = Path("data")
SCALED_ROOT = Path("data/scaled")

STATIC_TABLES = [
    "specialties",
    "departments",
    "providers",
    "patients"
]

SCALED_TABLES = [
    "encounters",
    "diagnoses",
    "procedures",
    "billing"
]

PRIMARY_KEYS = {
    "encounters": "encounter_id",
    "diagnoses": "diagnosis_id",
    "procedures": "procedure_id",
    "billing": "billing_id"
}


def file_hash(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def inspect_table(folder, table, encounter_ids=None):

    ids = set()
    rows = 0
    duplicates = 0
    orphans = 0
    null_refs = 0

    with (folder / f"{table}.csv").open(
        encoding="utf-8-sig", newline=""
    ) as file:

        reader = csv.DictReader(file)

        for row in reader:

            rows += 1
            pk = int(row[PRIMARY_KEYS[table]])

            if pk in ids:
                duplicates += 1

            ids.add(pk)

            if encounter_ids is not None:

                ref = row["encounter_id"]

                if ref == "":
                    null_refs += 1

                elif int(ref) not in encounter_ids:
                    orphans += 1

    return {
        "rows": rows,
        "duplicates": duplicates,
        "orphans": orphans,
        "null_refs": null_refs,
        "ids": ids if table == "encounters" else None
    }


def inspect_dataset(folder):

    results = {}

    results["encounters"] = inspect_table(
        folder, "encounters"
    )

    encounter_ids = results["encounters"]["ids"]

    for table in ["diagnoses", "procedures", "billing"]:

        results[table] = inspect_table(
            folder, table, encounter_ids
        )

    return results


source = inspect_dataset(SOURCE_DIR)

for factor in [4, 12]:

    folder = SCALED_ROOT / f"factor_{factor}"

    print(f"\nVALIDATING FACTOR {factor}")
    print("-" * 60)

    passed = True

    for table in STATIC_TABLES:

        unchanged = (
            file_hash(SOURCE_DIR / f"{table}.csv")
            == file_hash(folder / f"{table}.csv")
        )

        passed = passed and unchanged

        print(f"{table}: unchanged={unchanged}")

    scaled = inspect_dataset(folder)

    for table in SCALED_TABLES:

        original = source[table]
        result = scaled[table]

        valid = (
            result["rows"] == original["rows"] * factor
            and result["duplicates"] == 0
            and result["orphans"] == original["orphans"] * factor
            and result["null_refs"] == original["null_refs"] * factor
        )

        passed = passed and valid

        print(f"\n{table}")
        print(f"Rows: {result['rows']:,}")
        print(f"Duplicate IDs: {result['duplicates']:,}")
        print(f"Orphaned references: {result['orphans']:,}")
        print(f"NULL references: {result['null_refs']:,}")
        print(f"Status: {'PASS' if valid else 'FAIL'}")

    print(f"\nOverall: {'PASS' if passed else 'FAIL'}")