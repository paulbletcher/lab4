<#
.SYNOPSIS
Load and validate the isolated factor-4 or factor-12 baseline database.
.EXAMPLE
powershell -NoProfile -File scripts/load_scaled.ps1 -Factor 4
.EXAMPLE
powershell -NoProfile -File scripts/load_scaled.ps1 -Factor 12
.NOTES
Requires the existing Docker data and setup SQL mounts. No credentials are read
or logged. Populated databases are validated and never reloaded. Unexpected or
partially loaded schemas require manual investigation; this script refuses them.
Evidence is retained in a separate UTC-stamped directory for every invocation.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet(4, 12)]
    [int]$Factor,

    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9_.-]*$')]
    [string]$Container = 'healthtech_de04',

    [ValidatePattern('^[a-zA-Z_][a-zA-Z0-9_]*$')]
    [string]$DatabaseUser = 'healthtech_admin'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
# The target is derived, not accepted as an arbitrary database argument.
$database = "healthtech_bench_$Factor"
$scaleName = if ($Factor -eq 4) { 'default_scale' } else { '3x_scale' }
$startedUtc = [DateTime]::UtcNow
$runName = $startedUtc.ToString('yyyyMMddTHHmmssfffZ')
$evidenceDir = Join-Path $projectRoot "results/baseline/$scaleName/$runName"
$null = New-Item -ItemType Directory -Path $evidenceDir -Force
$utf8 = New-Object System.Text.UTF8Encoding($false)
$savedOutputEncoding = $OutputEncoding
$OutputEncoding = $utf8

$tables = [ordered]@{
    specialties = @{ Key = 'specialty_id'; Rows = 12 }
    departments = @{ Key = 'department_id'; Rows = 33 }
    providers = @{ Key = 'provider_id'; Rows = 318 }
    patients = @{ Key = 'patient_id'; Rows = 40520 }
    encounters = @{ Key = 'encounter_id'; Rows = 138688 * $Factor }
    diagnoses = @{ Key = 'diagnosis_id'; Rows = 255612 * $Factor }
    procedures = @{ Key = 'procedure_id'; Rows = 126377 * $Factor }
    billing = @{ Key = 'billing_id'; Rows = 136612 * $Factor }
}

function Save-Json($Name, $Value) {
    $json = ConvertTo-Json -InputObject $Value -Depth 12
    [IO.File]::WriteAllText((Join-Path $evidenceDir $Name), $json, $utf8)
}

function Invoke-Psql([string]$Target, [string]$Sql) {
    if ($Target -notin @('postgres', 'healthtech_bench_4', 'healthtech_bench_12')) {
        throw 'Refusing an unapproved database target.'
    }
    # SQLSTATE-only errors prevent COPY failures from exposing clinical records.
    # Temporarily allow native stderr capture in Windows PowerShell 5.1.
    $previousPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $output = @($Sql | & docker exec -i -e PGCLIENTENCODING=UTF8 $Container `
            psql -X -q -A -t -U $DatabaseUser -d $Target `
            -v ON_ERROR_STOP=1 -v VERBOSITY=sqlstate -v SHOW_CONTEXT=never 2>&1)
        $exitCode = $LASTEXITCODE
    }
    finally { $ErrorActionPreference = $previousPreference }
    if ($exitCode -ne 0) {
        # Do not persist or echo native stderr, which may contain sensitive data.
        $states = [regex]::Matches(($output -join "`n"), 'ERROR:\s+([0-9A-Z]{5})') |
            ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique
        throw "psql failed against $Target (exit $exitCode; SQLSTATE: $($states -join ',')). Native details suppressed."
    }
    return ($output -join "`n").Trim()
}

function Get-InputHashes {
    $files = @(Get-ChildItem (Join-Path $projectRoot 'data') -Filter '*.csv' -File)
    $files += @(Get-ChildItem (Join-Path $projectRoot 'data/source') -Filter '*.csv' -File)
    $files += @(Get-ChildItem (Join-Path $projectRoot "data/scaled/factor_$Factor") -Filter '*.csv' -File)
    $files += @(Get-Item (Join-Path $projectRoot 'sql/00_setup/schema.sql'))
    $files += @(Get-Item (Join-Path $projectRoot 'sql/00_setup/load.sql'))
    foreach ($file in ($files | Sort-Object FullName -Unique)) {
        [pscustomobject]@{
            path = $file.FullName.Substring($projectRoot.Length + 1).Replace('\', '/')
            sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        }
    }
}

function Get-Validation {
    $tableQueries = foreach ($name in $tables.Keys) {
        $key = $tables[$name].Key
        $expected = $tables[$name].Rows
        @"
SELECT '$name' AS table_name, $expected::bigint AS expected_rows,
       count(*) AS actual_rows, count(DISTINCT $key) AS distinct_primary_keys,
       count(*) FILTER (WHERE $key IS NULL) AS null_primary_keys,
       EXISTS (
           SELECT 1 FROM pg_index i
           JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = i.indkey[0]
           WHERE i.indrelid = 'clinical.$name'::regclass
             AND i.indisprimary AND i.indisunique AND i.indisvalid AND i.indisready
             AND i.indnkeyatts = 1 AND a.attname = '$key'
       ) AS primary_key_valid
FROM clinical.$name
"@
    }
    $unionSql = $tableQueries -join "`nUNION ALL`n"
    # OFFSET 0 retains correlated primary-key probes for these validation-only
    # reference checks. It avoids parallel hash tables exceeding Docker's /dev/shm
    # without changing server settings or the baseline business queries.
    $sql = @"
BEGIN READ ONLY;
SELECT json_build_object(
    'database', current_database(),
    'server_version', current_setting('server_version'),
    'measured_at_utc', to_char(clock_timestamp() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
    'size_bytes', pg_database_size(current_database()),
    'size_pretty', pg_size_pretty(pg_database_size(current_database())),
    'tables', (SELECT json_agg(row_to_json(t)) FROM ($unionSql) t),
    'orphaned_encounter_references', json_build_object(
        'diagnoses', (SELECT count(*) FROM clinical.diagnoses d WHERE d.encounter_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM clinical.encounters e WHERE e.encounter_id = d.encounter_id OFFSET 0)),
        'procedures', (SELECT count(*) FROM clinical.procedures p WHERE p.encounter_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM clinical.encounters e WHERE e.encounter_id = p.encounter_id OFFSET 0)),
        'billing', (SELECT count(*) FROM clinical.billing b WHERE b.encounter_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM clinical.encounters e WHERE e.encounter_id = b.encounter_id OFFSET 0))
    ),
    'null_billing_encounter_references', (SELECT count(*) FROM clinical.billing WHERE encounter_id IS NULL),
    'index_count', (SELECT count(*) FROM pg_indexes WHERE schemaname = 'clinical'),
    'foreign_key_count', (SELECT count(*) FROM pg_constraint WHERE connamespace = 'clinical'::regnamespace AND contype = 'f'),
    'analyze_statistics', (SELECT json_agg(row_to_json(s)) FROM (
        SELECT relname AS table_name, last_analyze FROM pg_stat_user_tables
        WHERE schemaname = 'clinical' ORDER BY relname
    ) s)
)::text;
COMMIT;
"@
    [IO.File]::WriteAllText((Join-Path $evidenceDir 'validation.sql'), $sql, $utf8)
    return (Invoke-Psql $database $sql | ConvertFrom-Json)
}

function Assert-Validation($Result) {
    if ($Result.database -ne $database -or @($Result.tables).Count -ne 8) {
        throw 'Validation target or table inventory does not match.'
    }
    foreach ($table in $Result.tables) {
        if ($table.actual_rows -ne $table.expected_rows -or
            $table.distinct_primary_keys -ne $table.actual_rows -or
            $table.null_primary_keys -ne 0 -or -not $table.primary_key_valid) {
            throw "Count or primary-key validation failed for $($table.table_name). No reload attempted."
        }
    }
    if ($Result.orphaned_encounter_references.billing -ne (311 * $Factor) -or
        $Result.orphaned_encounter_references.diagnoses -ne 0 -or
        $Result.orphaned_encounter_references.procedures -ne 0 -or
        $Result.null_billing_encounter_references -ne 0 -or
        $Result.index_count -ne 8 -or $Result.foreign_key_count -ne 0) {
        throw 'Reference or baseline schema validation failed. No reload attempted.'
    }
}

try {
    Write-Host "Inspecting $database (factor $Factor)."
    $beforeHashes = @(Get-InputHashes)
    Save-Json 'input_hashes_before.json' $beforeHashes
    $loadTemplate = [IO.File]::ReadAllText((Join-Path $projectRoot 'sql/00_setup/load.sql'))
    foreach ($name in $tables.Keys) {
        $localCsv = Join-Path $projectRoot "data/scaled/factor_$Factor/$name.csv"
        if (-not (Test-Path -LiteralPath $localCsv -PathType Leaf)) {
            throw "Required scaled input is missing: $name.csv"
        }
        $null = & docker exec $Container test -r "/lab/data/scaled/factor_$Factor/$name.csv"
        if ($LASTEXITCODE -ne 0) { throw "Container cannot read the scaled $name.csv." }
    }
    # Confirm the read-only mounted templates match the local supplied originals.
    foreach ($name in @('schema.sql', 'load.sql')) {
        $mountedHash = & docker exec $Container sha256sum "/lab/sql/00_setup/$name"
        if ($LASTEXITCODE -ne 0) { throw "Cannot verify mounted $name." }
        $localHash = (Get-FileHash (Join-Path $projectRoot "sql/00_setup/$name")).Hash
        if (($mountedHash -split '\s+')[0] -ne $localHash) { throw "Mounted $name differs from the local template." }
    }

    $exists = Invoke-Psql 'postgres' "SELECT EXISTS (SELECT 1 FROM pg_database WHERE datname = '$database');"
    $databaseCreated = $exists -eq 'f'
    if ($databaseCreated) {
        $null = Invoke-Psql 'postgres' "CREATE DATABASE $database;"
    }
    $preflightSql = @'
SELECT json_build_object(
    'database', current_database(),
    'clinical_exists', EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'clinical'),
    'user_relations', (SELECT COALESCE(json_agg(json_build_object('schema', n.nspname, 'name', c.relname, 'kind', c.relkind)), '[]'::json)
        FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname NOT IN ('pg_catalog', 'information_schema')
          AND n.nspname NOT LIKE 'pg_toast%' AND c.relkind IN ('r','p','v','m','f','S'))
)::text;
'@
    $preflight = Invoke-Psql $database $preflightSql | ConvertFrom-Json
    Save-Json 'preflight.json' $preflight
    if ($preflight.database -ne $database) { throw 'Target verification failed.' }
    $relations = @($preflight.user_relations)
    if ($preflight.clinical_exists) {
        if ($relations.Count -ne 8) { throw 'Existing schema has an unexpected relation inventory; refusing changes.' }
        foreach ($relation in $relations) {
            if ($relation.schema -ne 'clinical' -or $relation.kind -ne 'r' -or
                $relation.name -notin @($tables.Keys)) { throw 'Unexpected existing relation; refusing changes.' }
        }
        $countsSql = ($tables.Keys | ForEach-Object {
            "SELECT '$_' AS table_name, count(*) AS row_count FROM clinical.$_"
        }) -join ' UNION ALL '
        $counts = Invoke-Psql $database "SELECT json_agg(row_to_json(t)) FROM ($countsSql) t;" | ConvertFrom-Json
        Save-Json 'preload_counts.json' $counts
        $hasRecords = @($counts | Where-Object { $_.row_count -gt 0 }).Count -gt 0
    }
    else {
        if ($relations.Count -gt 0) { throw 'Database contains unexpected relations; refusing schema initialization.' }
        $hasRecords = $false
    }

    $guard = @'
DO $guard$
BEGIN
    IF current_database() <> '__DATABASE__' OR current_database() = 'healthtech' THEN
        RAISE EXCEPTION 'Unsafe database target';
    END IF;
END
$guard$;
'@
    $guard = $guard.Replace('__DATABASE__', $database)
    if ($hasRecords) {
        Write-Host 'Existing records found: validating before skipping the load.'
        $existing = Get-Validation
        Save-Json 'existing_validation.json' $existing
        Assert-Validation $existing
        $action = 'skipped_existing_validated_data'
    }
    else {
        $initializeSql = ''
        if (-not $preflight.clinical_exists) {
            # The supplied destructive DROP is reached only after a same-session
            # target check and confirmation that the clinical schema is absent.
            $initializeSql = @'
DO $guard$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'clinical') THEN
        RAISE EXCEPTION 'Schema appeared after preflight; refusing DROP';
    END IF;
END
$guard$;
\i /lab/sql/00_setup/schema.sql
'@
        }
        $tableList = ($tables.Keys | ForEach-Object { "clinical.$_" }) -join ', '
        $emptyChecks = ($tables.Keys | ForEach-Object {
            "IF EXISTS (SELECT 1 FROM clinical.$_) THEN RAISE EXCEPTION 'Target is no longer empty'; END IF;"
        }) -join "`n"
        $adjustedLoad = $loadTemplate
        foreach ($name in $tables.Keys) {
            $oldPath = "'data/$name.csv'"
            if (-not $adjustedLoad.Contains($oldPath)) { throw "Template path missing for $name." }
            $adjustedLoad = $adjustedLoad.Replace($oldPath, "'/lab/data/scaled/factor_$Factor/$name.csv'")
        }
        if ([regex]::Matches($adjustedLoad, '(?m)^\\copy\s').Count -ne 8) {
            throw 'Expected exactly eight COPY commands in supplied load.sql.'
        }
        $loadSql = @"
BEGIN;
$guard
SELECT pg_advisory_xact_lock(hashtext(current_database()), 20402);
$initializeSql
LOCK TABLE $tableList IN SHARE ROW EXCLUSIVE MODE;
DO `$guard`$
BEGIN
$emptyChecks
END
`$guard`$;
$adjustedLoad
COMMIT;
"@
        [IO.File]::WriteAllText((Join-Path $evidenceDir 'prepared_load.sql'), $loadSql, $utf8)
        Write-Host "Loading factor $Factor in one transaction."
        $loadOutput = Invoke-Psql $database $loadSql
        [IO.File]::WriteAllText((Join-Path $evidenceDir 'load_output.txt'), $loadOutput, $utf8)
        $action = 'loaded_empty_database'
    }

    # Explicit per-table ANALYZE avoids operating on unrelated schemas.
    # The supplied load.sql also performs ANALYZE in newly loaded targets.
    $analyzeSql = ($tables.Keys | ForEach-Object { "ANALYZE clinical.$_;" }) -join "`n"
    $null = Invoke-Psql $database "BEGIN;`n$guard`n$analyzeSql`nCOMMIT;"
    Write-Host 'Checking exact row counts, primary keys, references and database size.'
    $result = Get-Validation
    Save-Json 'database_validation.json' $result
    Assert-Validation $result
    if (@($result.analyze_statistics | Where-Object { $null -eq $_.last_analyze }).Count -gt 0) {
        throw 'ANALYZE evidence is missing for at least one table.'
    }
    $afterHashes = @(Get-InputHashes)
    Save-Json 'input_hashes_after.json' $afterHashes
    if (Compare-Object $beforeHashes $afterHashes -Property path, sha256) {
        throw 'An input file changed during the run.'
    }
    $total = ($result.tables | Measure-Object -Property actual_rows -Sum).Sum
    $summary = [ordered]@{
        status = 'PASS'
        started_at_utc = $startedUtc.ToString('o')
        completed_at_utc = [DateTime]::UtcNow.ToString('o')
        factor = $Factor
        database = $database
        database_created = $databaseCreated
        schema_created = -not $preflight.clinical_exists
        action = $action
        total_rows = [long]$total
        size_bytes = $result.size_bytes
        size_pretty = $result.size_pretty
        orphaned_billing_references = $result.orphaned_encounter_references.billing
        inputs_unchanged = $true
        performance_benchmark_started = $false
    }
    Save-Json 'summary.json' $summary
    Write-Host "PASS: $database; $total rows; $($result.size_bytes) bytes ($($result.size_pretty)); $action."
    Write-Host "Evidence: $evidenceDir"
}
catch {
    Save-Json 'failure.json' ([ordered]@{
        status = 'FAIL'; database = $database; timestamp_utc = [DateTime]::UtcNow.ToString('o')
        error = $_.Exception.Message
    })
    throw
}
finally {
    $OutputEncoding = $savedOutputEncoding
}
