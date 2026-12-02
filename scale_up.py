
import argparse
import csv
import shutil
from pathlib import Path


# -----------------------------------------
# 1. CONFIGURATION
# -----------------------------------------

DEFAULT_SCALE_FACTOR = 4
DEFAULT_INPUT_DIR = Path("data")
DEFAULT_OUTPUT_ROOT = Path("data") / "scaled"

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


# -----------------------------------------
# 2. COMMAND-LINE ARGUMENTS
# -----------------------------------------

def parse_args():

    parser = argparse.ArgumentParser(
        description="Scale the HealthTech clinical dataset."
    )

    parser.add_argument(
        "--factor",
        type=int,
        default=DEFAULT_SCALE_FACTOR
    )

    parser.add_argument(
        "--input-dir",
        type=Path,
        default=DEFAULT_INPUT_DIR
    )

    parser.add_argument(
        "--output-root",
        type=Path,
        default=DEFAULT_OUTPUT_ROOT
    )

    args = parser.parse_args()

    if args.factor < 1:
        parser.error("Scale factor must be at least 1.")

    return args


# -----------------------------------------
# 3. INTEGER VALIDATION
# -----------------------------------------

def parse_integer(value, description):

    if value is None or value.strip() == "":
        raise ValueError(f"Missing ID in {description}")

    try:
        return int(value)
    except ValueError:
        raise ValueError(
            f"Invalid integer ID '{value}' in {description}"
        )


# -----------------------------------------
# 4. INSPECT SOURCE TABLES
# -----------------------------------------

def scan_table(file_path, primary_key):

    row_count = 0
    max_primary_key = 0
    max_encounter_reference = 0

    with file_path.open(
        "r", encoding="utf-8-sig", newline=""
    ) as file:

        reader = csv.DictReader(file)

        if primary_key not in (reader.fieldnames or []):
            raise ValueError(
                f"{primary_key} missing from {file_path}"
            )

        for row in reader:

            primary_id = parse_integer(
                row[primary_key],
                file_path.name
            )

            max_primary_key = max(
                max_primary_key, primary_id
            )

            row_count += 1

            if "encounter_id" in row:
                reference = row["encounter_id"]

                if reference not in (None, ""):
                    reference_id = parse_integer(
                        reference,
                        file_path.name
                    )

                    max_encounter_reference = max(
                        max_encounter_reference,
                        reference_id
                    )

    return row_count, max_primary_key, max_encounter_reference


# -----------------------------------------
# 5. BUILD ENCOUNTER LOOKUP
# -----------------------------------------

def build_encounter_index(file_path):

    encounter_index = {}

    with file_path.open(
        "r", encoding="utf-8-sig", newline=""
    ) as file:

        reader = csv.DictReader(file)

        for row_index, row in enumerate(reader):

            encounter_id = parse_integer(
                row["encounter_id"],
                file_path.name
            )

            if encounter_id in encounter_index:
                raise ValueError(
                    f"Duplicate encounter ID: {encounter_id}"
                )

            encounter_index[encounter_id] = row_index

    return encounter_index


# -----------------------------------------
# 6. SCALE ACTIVITY TABLES
# -----------------------------------------

def scale_table(
    table,
    input_dir,
    output_dir,
    factor,
    table_stats,
    encounter_index,
    encounter_count,
    encounter_id_start
):

    source_file = input_dir / f"{table}.csv"
    output_file = output_dir / f"{table}.csv"

    primary_key = PRIMARY_KEYS[table]

    row_count, max_primary_key = table_stats[table]

    with source_file.open(
        "r", encoding="utf-8-sig", newline=""
    ) as source:

        reader = csv.DictReader(source)
        fieldnames = reader.fieldnames

        with output_file.open(
            "w", encoding="utf-8", newline=""
        ) as destination:

            writer = csv.DictWriter(
                destination,
                fieldnames=fieldnames
            )

            writer.writeheader()

            # Preserve original records.
            writer.writerows(reader)

            # Generate additional copies.
            for replica in range(1, factor):

                with source_file.open(
                    "r", encoding="utf-8-sig", newline=""
                ) as source_copy:

                    reader_copy = csv.DictReader(source_copy)

                    for row_index, row in enumerate(reader_copy):

                        # Give each copied record a unique ID.
                        if table == "encounters":

                            new_encounter_id = (
                                encounter_id_start
                                + (replica - 1) * encounter_count
                                + row_index + 1
                            )

                            row["encounter_id"] = str(
                                new_encounter_id
                            )

                        else:

                            new_primary_id = (
                                max_primary_key
                                + (replica - 1) * row_count
                                + row_index + 1
                            )

                            row[primary_key] = str(
                                new_primary_id
                            )

                            # Remap valid encounter references.
                            # Preserve NULL and orphaned references.
                            reference = row["encounter_id"]

                            if reference not in (None, ""):

                                old_encounter_id = int(reference)

                                original_index = encounter_index.get(
                                    old_encounter_id
                                )

                                if original_index is not None:

                                    new_encounter_id = (
                                        encounter_id_start
                                        + (replica - 1) * encounter_count
                                        + original_index + 1
                                    )

                                    row["encounter_id"] = str(
                                        new_encounter_id
                                    )

                        writer.writerow(row)

    print(
        f"{table}: {row_count:,} -> "
        f"{row_count * factor:,} rows"
    )


# -----------------------------------------
# 7. MAIN SCALING FUNCTION
# -----------------------------------------

def scale_up(input_dir, output_dir, factor):

    # Check source files.
    all_tables = STATIC_TABLES + SCALED_TABLES

    for table in all_tables:

        file_path = input_dir / f"{table}.csv"

        if not file_path.is_file():
            raise FileNotFoundError(
                f"Missing source file: {file_path}"
            )

    # Inspect encounters.
    encounter_file = input_dir / "encounters.csv"

    encounter_index = build_encounter_index(
        encounter_file
    )

    encounter_count, encounter_max, encounter_refs = (
        scan_table(encounter_file, "encounter_id")
    )

    table_stats = {}
    max_encounter_reference = max(
        encounter_max, encounter_refs
    )

    # Inspect child activity tables.
    for table in ["diagnoses", "procedures", "billing"]:

        row_count, max_pk, max_reference = scan_table(
            input_dir / f"{table}.csv",
            PRIMARY_KEYS[table]
        )

        table_stats[table] = (row_count, max_pk)

        max_encounter_reference = max(
            max_encounter_reference,
            max_reference
        )

    table_stats["encounters"] = (
        encounter_count, encounter_max
    )

    # New encounter IDs start above every existing
    # encounter reference, including orphaned references.
    encounter_id_start = max_encounter_reference

    # Refuse to overwrite existing output.
    output_dir.parent.mkdir(
        parents=True,
        exist_ok=True
    )

    output_dir.mkdir(
        parents=True,
        exist_ok=False
    )

    print("\nGenerating scaled dataset...")
    print(f"Scale factor: {factor}")
    print(f"Output: {output_dir}\n")

    # Copy reference tables unchanged.
    for table in STATIC_TABLES:

        shutil.copy2(
            input_dir / f"{table}.csv",
            output_dir / f"{table}.csv"
        )

        print(f"{table}: unchanged")

    # Scale activity tables.
    for table in SCALED_TABLES:

        scale_table(
            table=table,
            input_dir=input_dir,
            output_dir=output_dir,
            factor=factor,
            table_stats=table_stats,
            encounter_index=encounter_index,
            encounter_count=encounter_count,
            encounter_id_start=encounter_id_start
        )

    print("\nDataset generation completed successfully.")


# -----------------------------------------
# 8. PROGRAM ENTRY POINT
# -----------------------------------------

def main():

    args = parse_args()

    output_dir = (
        args.output_root / f"factor_{args.factor}"
    )

    scale_up(
        input_dir=args.input_dir,
        output_dir=output_dir,
        factor=args.factor
    )


if __name__ == "__main__":
    main()
