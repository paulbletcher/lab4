<#
.SYNOPSIS
Sequential DE04 cold-buffer, priming, five-warm and EXPLAIN measurements.
.DESCRIPTION
Prepare writes SQL/manifests without Docker access. Run requires review
acknowledgement. Each pair verifies its target, restarts the local container,
polls pg_isready, then opens one psql session for cold, prime, five warm and plan.
No benchmark table is scanned between restart and the cold reporting statement.

Restart resets PostgreSQL shared buffers; OS caches may remain warm. This is the
user-reviewed provisional procedure, not an official programme cold procedure.
The shared programme measurement template was not found; local JSON is used.

TimeoutSeconds (default 120) is a client watchdog for each execution stage,
including guards/result handling but excluding restart/readiness. On expiry,
pg_cancel_backend targets ONLY this runner's uniquely named connection, with a
30-second cancellation grace period. Timeout samples are NULL. No PostgreSQL
timeout setting is changed. Control SQL has a 20-second GNU timeout, plus 5-second
grace; readiness uses ReadinessTimeoutSeconds. Recoverable SQL errors allow the
remaining stages to be attempted. Broken sessions mark later stages not attempted.
With -FailFast, the first failure stops the entire run with a terminating error;
partial evidence and explicit not-attempted stages are saved before exit.

Only the unchanged reporting statement is timed with psql \timing. Report output
goes to /dev/null. Timings include result transfer/client handling, excluding
connection, restart, BEGIN, guards and COMMIT. EXPLAIN (ANALYZE, BUFFERS, FORMAT
JSON) is an additional execution. A median requires five successful warm runs.
Scaled datasets reuse patient IDs and encounter dates, potentially increasing
readmission self-join workloads disproportionately.

For later reporting runs use Layer, QueryDirectory, SchemaName and TableNames.
DatabasePrefix permits only healthtech_bench or healthtech_reporting, at factor
4 or 12. The original healthtech database is never an allowed SQL target. Queries
must contain one SELECT/WITH, either wrapped in BEGIN TRANSACTION READ ONLY ...
COMMIT or (for Layer reporting) standalone. The runner supplies the read-only
transaction in both cases. Only the SQL subset/functions used by these reports
are accepted; this is not a general-purpose SQL runner.
.EXAMPLE
powershell -NoProfile -File scripts/run_measurements.ps1 -Mode Prepare
.EXAMPLE
powershell -NoProfile -File scripts/run_measurements.ps1 -Mode Run -ProcedureReviewed -TimeoutSeconds 120
#>
[CmdletBinding()]
param(
    [ValidateSet('Prepare','Run')][string]$Mode='Prepare',
    [ValidateSet(4,12)][int[]]$Factor=@(4,12),
    [switch]$ProcedureReviewed,
    [switch]$FailFast,
    [ValidateRange(1,86400)][int]$TimeoutSeconds=120,
    [ValidateRange(10,600)][int]$ReadinessTimeoutSeconds=90,
    [ValidateSet('baseline','reporting')][string]$Layer='baseline',
    [ValidateSet('healthtech_bench','healthtech_reporting')][string]$DatabasePrefix='healthtech_bench',
    [string]$QueryDirectory='',
    [ValidatePattern('^[a-zA-Z_][a-zA-Z0-9_]*$')][string]$SchemaName='clinical',
    [ValidatePattern('^[a-zA-Z_][a-zA-Z0-9_]*$')][string[]]$TableNames=@('specialties','departments','providers','patients','encounters','diagnoses','procedures','billing'),
    [ValidateSet('healthtech_de04')][string]$Container='healthtech_de04',
    [ValidatePattern('^[a-zA-Z_][a-zA-Z0-9_]*$')][string]$DatabaseUser='healthtech_admin'
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$projectRoot=Split-Path -Parent $PSScriptRoot
if (-not $QueryDirectory) { $QueryDirectory=Join-Path $projectRoot 'sql/02_baseline_queries' }
$QueryDirectory=(Resolve-Path -LiteralPath $QueryDirectory).Path
$utf8=New-Object System.Text.UTF8Encoding($false)
$runId=[DateTime]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')
$resultRoot=Join-Path $projectRoot "results/$Layer"
$baseCounts=[ordered]@{ specialties=12; departments=33; providers=318; patients=40520; encounters=138688; diagnoses=255612; procedures=126377; billing=136612 }
if ($Mode -eq 'Run' -and -not $ProcedureReviewed) { throw 'Review acknowledgement required: pass -ProcedureReviewed.' }

function Write-Json([string]$Path,$Value) {
    [IO.File]::WriteAllText($Path,(ConvertTo-Json -InputObject $Value -Depth 40),$utf8)
}
function Relative-Path([string]$Path) {
    if ($Path.StartsWith($projectRoot+[IO.Path]::DirectorySeparatorChar)) { return $Path.Substring($projectRoot.Length+1).Replace('\','/') }
    return $Path
}
function Assert-Target([string]$Database) {
    if ($Database -notmatch '^healthtech_(bench|reporting)_(4|12)$' -or $Database -eq 'healthtech') { throw 'Refusing an unapproved database target.' }
}
function Read-Query([IO.FileInfo]$File) {
    $text=[IO.File]::ReadAllText($File.FullName)
    # Mask line comments and ordinary SQL string literals, preserving offsets.
    # Unsupported quoting/comments fail closed below, rather than hiding tokens.
    $masked=[regex]::Replace($text,"(?m)--[^\r\n]*|'(?:''|[^'\\])*'", {
        param($token)
        [regex]::Replace($token.Value,'[^\r\n]',' ')
    })
    $match=[regex]::Match($masked,'(?is)\A\s*BEGIN\s+TRANSACTION\s+READ\s+ONLY\s*;(?<body>.*?)\bCOMMIT\s*;\s*\z')
    if ($match.Success) {
        $part=$match.Groups['body']
        $body=$text.Substring($part.Index,$part.Length)
        $check=$part.Value.Trim()
    } elseif ($Layer -eq 'reporting') {
        $body=$text
        $check=$masked.Trim()
    } else { throw "Unsupported read-only transaction format: $($File.Name)" }
    if ($check -notmatch '^(?is)(SELECT|WITH)\b' -or -not $check.EndsWith(';') -or
        [regex]::Matches($check,';').Count -ne 1 -or
        $check -notmatch '\A[\sA-Za-z0-9_.,()*+/%<>=!|&^~:;\-]+\z' -or
        $check -match '/\*|\*/|(?<!:):(?!:)' -or
        $check -match '(?i)\b(INSERT|UPDATE|DELETE|MERGE|CREATE|ALTER|DROP|TRUNCATE|COPY|CALL|DO|SET|RESET|INTO|BEGIN|COMMIT|END|ROLLBACK|ABORT|START|SAVEPOINT|RELEASE|GRANT|REVOKE|VACUUM|ANALYZE|EXPLAIN|EXECUTE|PREPARE|DEALLOCATE|DISCARD|LOAD|IMPORT|REFRESH|REINDEX|CLUSTER|LOCK|SHARE|LISTEN|UNLISTEN|NOTIFY|CHECKPOINT|COMMENT|SECURITY|REASSIGN)\b') {
        throw "Expected one inspected read-only reporting statement: $($File.Name)"
    }
    # SELECT can invoke functions with side effects even in a read-only transaction.
    # Permit only existing report functions and SQL constructs followed by '('.
    if ($check -match '(?i)\b[A-Za-z_]\w*\s*\.\s*[A-Za-z_]\w*\s*\(') {
        throw "Qualified function calls are not supported: $($File.Name)"
    }
    foreach ($call in [regex]::Matches($check,'(?i)\b([A-Za-z_][A-Za-z0-9_]*)\s*\(')) {
        if ($call.Groups[1].Value -notin @('COUNT','SUM','MAX','DATE_TRUNC','ROUND','NULLIF','AS','IN','EXISTS')) {
            throw "Unsupported function or SQL construct: $($File.Name)"
        }
    }
    [pscustomobject]@{ name=$File.BaseName; path=$File.FullName; sha256=(Get-FileHash $File.FullName).Hash; statement=$body }
}
function Assert-Unchanged($Query) {
    if ((Get-FileHash -LiteralPath $Query.path).Hash -ne $Query.sha256) { throw "Source query changed: $($Query.name)" }
}
function Guard-Sql([string]$Database) {
    Assert-Target $Database
    return @'
DO $guard$
BEGIN
  IF current_database() <> '__DATABASE__' THEN RAISE EXCEPTION 'Wrong benchmark target'; END IF;
  IF EXISTS (SELECT 1 FROM pg_stat_activity WHERE pid <> pg_backend_pid()
      AND backend_type='client backend' AND (state IS DISTINCT FROM 'idle' OR xact_start IS NOT NULL))
  THEN RAISE EXCEPTION 'Competing client workload'; END IF;
END
$guard$;
'@.Replace('__DATABASE__',$Database)
}
function Control-Sql([string]$Database,[string]$Sql) {
    Assert-Target $Database
    $preference=$ErrorActionPreference
    try {
        $ErrorActionPreference='Continue'
        $output=@($Sql | & docker exec -i -e LC_ALL=C -e PGCLIENTENCODING=UTF8 -e PGAPPNAME=de04_control $Container `
            timeout --signal=INT --kill-after=5s 20s psql -X -q -A -t -P pager=off -U $DatabaseUser -d $Database `
            -v ON_ERROR_STOP=1 -v VERBOSITY=sqlstate -v SHOW_CONTEXT=never 2>&1)
        $code=$LASTEXITCODE
    } finally { $ErrorActionPreference=$preference }
    if ($code -ne 0) {
        $states=[regex]::Matches(($output -join "`n"),'ERROR:\s+([0-9A-Z]{5})') | ForEach-Object { $_.Groups[1].Value }
        throw "Control SQL failed (exit $code; SQLSTATE $($states -join ',')). Native details suppressed."
    }
    return ($output -join "`n").Trim()
}
function Resource-Snapshot {
    $values=& docker inspect $Container --format '{{.HostConfig.NanoCpus}} {{.HostConfig.Memory}} {{.HostConfig.ShmSize}}'
    if ($LASTEXITCODE -ne 0) { throw 'Cannot inspect container resource limits.' }
    $parts=$values.Trim() -split '\s+'
    return [ordered]@{ cpu_nano_units=[long]$parts[0]; memory_bytes=[long]$parts[1]; shared_memory_bytes=[long]$parts[2] }
}
function Restart-ForCold([string]$Database) {
    # Identity/activity checks happen BEFORE restart; they cannot warm the cold run.
    $identity=Control-Sql $Database ("BEGIN READ ONLY;`n$(Guard-Sql $Database)`nSELECT current_database();`nCOMMIT;")
    if ($identity -ne $Database) { throw 'Pre-restart database identity check failed.' }
    $started=[DateTime]::UtcNow
    $null=& docker restart --time 30 $Container
    if ($LASTEXITCODE -ne 0) { throw 'Container restart failed.' }
    $watch=[Diagnostics.Stopwatch]::StartNew(); $attempts=0
    do {
        $attempts++
        $null=& docker exec $Container pg_isready -q -t 2 -U $DatabaseUser -d $Database
        if ($LASTEXITCODE -eq 0) { return [ordered]@{ started_at_utc=$started.ToString('o'); ready_at_utc=[DateTime]::UtcNow.ToString('o'); readiness_attempts=$attempts } }
        Start-Sleep -Milliseconds 500
    } while ($watch.Elapsed.TotalSeconds -lt $ReadinessTimeoutSeconds)
    throw "Readiness timeout after $ReadinessTimeoutSeconds seconds."
}
function Open-Session([string]$Database) {
    Assert-Target $Database
    $app='de04_'+[guid]::NewGuid().ToString('N')
    $info=New-Object Diagnostics.ProcessStartInfo
    $info.FileName='docker'
    # Interpolated command arguments are validated identifiers; SQL uses stdin.
    $info.Arguments="exec -i -e LC_ALL=C -e PGCLIENTENCODING=UTF8 -e PGAPPNAME=$app $Container stdbuf -oL -eL psql -X -q -A -t -P pager=off -U $DatabaseUser -d $Database -v ON_ERROR_STOP=1 -v VERBOSITY=sqlstate -v SHOW_CONTEXT=never"
    $info.UseShellExecute=$false; $info.CreateNoWindow=$true
    $info.RedirectStandardInput=$true; $info.RedirectStandardOutput=$true; $info.RedirectStandardError=$true
    $info.StandardOutputEncoding=$utf8; $info.StandardErrorEncoding=$utf8
    $process=New-Object Diagnostics.Process
    $process.StartInfo=$info
    $null=$process.Start()
    return [pscustomobject]@{ Process=$process; App=$app; Database=$Database; Pending=$null; ErrorTask=$process.StandardError.ReadToEndAsync(); Broken=$false }
}
function Close-Session($Session) {
    if ($null -eq $Session) { return }
    if (-not $Session.Process.HasExited) {
        try { $Session.Process.StandardInput.WriteLine('\q'); $Session.Process.StandardInput.Flush() } catch { }
        if (-not $Session.Process.WaitForExit(5000)) { $Session.Process.Kill(); $Session.Process.WaitForExit() }
    }
    $left=Control-Sql $Session.Database "SELECT count(*) FROM pg_stat_activity WHERE application_name='$($Session.App)';"
    if ([int]$left -gt 0) { $null=Control-Sql $Session.Database "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name='$($Session.App)' AND datname=current_database();" }
    $Session.Process.Dispose()
}
function Stage-Sql($Query,[string]$Database,[string]$Name) {
    $isPlan=$Name -eq 'plan'; $isTimed=$Name -eq 'cold' -or $Name -like 'warm_*'
    $statement=if ($isPlan) { "EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)`n"+$Query.statement } else { $Query.statement }
    $discard=if ($isPlan) { '\o' } else { '\o /dev/null' }
    $timing=if ($isTimed) { '\timing on' } else { '\timing off' }
    return @"
\timing off
BEGIN TRANSACTION READ ONLY;
$(Guard-Sql $Database)
$discard
\set ON_ERROR_STOP off
$timing
$statement
\timing off
\echo __RESULT_${Name}__ :ERROR :SQLSTATE
\o
COMMIT;
\set ON_ERROR_STOP on
\echo __END_${Name}__
"@
}
function Run-Stage($Session,$Query,[string]$Name,[string]$Sql) {
    $result=[ordered]@{ stage=$Name; status='not_attempted'; elapsed_ms=$null; sqlstate=$null; error=$null
        started_at_utc=[DateTime]::UtcNow.ToString('o'); completed_at_utc=$null; deadline_seconds=$TimeoutSeconds; client_watchdog_expired=$false }
    if ($Session.Broken) { $result.error='Session unavailable after a previous failure'; return $result }
    Assert-Unchanged $Query
    $lines=New-Object 'System.Collections.Generic.List[string]'
    $watch=[Diagnostics.Stopwatch]::StartNew()
    $Session.Process.StandardInput.WriteLine($Sql); $Session.Process.StandardInput.Flush()
    $ended=$false
    while (-not $ended) {
        if ($null -eq $Session.Pending) { $Session.Pending=$Session.Process.StandardOutput.ReadLineAsync() }
        if ($Session.Pending.Wait(100)) {
            $line=$Session.Pending.Result; $Session.Pending=$null
            if ($null -eq $line) { $Session.Broken=$true; break }
            if ($line -eq "__END_${Name}__") { $ended=$true; break }
            $lines.Add($line)
        }
        if (-not $result.client_watchdog_expired -and $watch.Elapsed.TotalSeconds -ge $TimeoutSeconds) {
            $result.client_watchdog_expired=$true
            $result.error="Client execution deadline exceeded ($TimeoutSeconds seconds)"
            try {
                $null=Control-Sql $Session.Database "SELECT pg_cancel_backend(pid) FROM pg_stat_activity WHERE application_name='$($Session.App)' AND datname=current_database();"
            } catch {
                if (-not $FailFast) { throw }
                $Session.Broken=$true
                $result.status='cancellation_failed'
                $result.error+='; cancellation failed: '+$_.Exception.Message
                $result.completed_at_utc=[DateTime]::UtcNow.ToString('o')
                return $result
            }
        }
        if ($result.client_watchdog_expired -and $watch.Elapsed.TotalSeconds -gt ($TimeoutSeconds+30)) { $Session.Broken=$true; break }
    }
    $result.completed_at_utc=[DateTime]::UtcNow.ToString('o')
    $text=$lines -join "`n"
    $stateMatch=[regex]::Match($text,"(?m)^__RESULT_${Name}__ (true|false) ([0-9A-Z]{5})$")
    if ($stateMatch.Success) { $result.sqlstate=$stateMatch.Groups[2].Value }
    if ($result.client_watchdog_expired) { $result.status='timeout' }
    elseif (-not $ended -or -not $stateMatch.Success) { $result.status='session_failed'; $result.error='psql exited or execution protocol failed'; $Session.Broken=$true }
    elseif ($stateMatch.Groups[1].Value -eq 'true') {
        $result.status='sql_error'
        $result.error=switch ($result.sqlstate) {
            '53100' { 'Storage/shared-memory allocation failure (SQLSTATE 53100); no tuning applied' }
            '57014' { 'Execution canceled (SQLSTATE 57014)' }
            default { "PostgreSQL execution failed (SQLSTATE $($result.sqlstate))" }
        }
    } else {
        $result.status='success'
        if ($Name -eq 'cold' -or $Name -like 'warm_*') {
            $times=[regex]::Matches($text,'(?m)^Time:\s+([0-9]+(?:\.[0-9]+)?)\s+ms(?:\s+\([^\r\n]*\))?$')
            if ($times.Count -ne 1) { $result.status='protocol_error'; $result.error='Expected exactly one statement timing' }
            else { $result.elapsed_ms=[double]::Parse($times[0].Groups[1].Value,[Globalization.CultureInfo]::InvariantCulture) }
        }
    }
    # Report rows were discarded by psql. Only known timing/protocol lines persist.
    $result['psql_timing_evidence']=@($lines | Where-Object { $_ -match '^Time:|^__RESULT_' })
    if ($Name -eq 'plan' -and $result.status -eq 'success') {
        $json=($lines | Where-Object { $_ -notmatch '^__RESULT_' }) -join "`n"
        try {
            $document=ConvertFrom-Json -InputObject $json; $plan=$document[0]
            if (@($document).Count -ne 1 -or $plan.psobject.Properties.Name -notcontains 'Execution Time' -or
                $plan.Plan.psobject.Properties.Name -notcontains 'Actual Rows' -or
                $plan.Plan.psobject.Properties.Name -notcontains 'Shared Hit Blocks') { throw 'Missing executed plan/buffer fields' }
            $result['plan_json']=$json; $result['plan_execution_time_ms']=$plan.'Execution Time'
        } catch { $result.status='protocol_error'; $result.error='Could not validate the executed JSON plan' }
    }
    Assert-Unchanged $Query
    return $result
}

$files=@(Get-ChildItem -LiteralPath $QueryDirectory -Filter '*.sql' -File)
if ($Layer -eq 'baseline') {
    $names=@('specialty_activity.sql','diagnosis_procedure_combinations.sql','readmission_rates.sql','monthly_specialty_revenue.sql')
    $files=@($names | ForEach-Object { Get-Item -LiteralPath (Join-Path $QueryDirectory $_) })
}
if ($files.Count -eq 0) { throw 'No reporting queries found.' }
$queries=@($files | ForEach-Object { Read-Query $_ })
$savedOutputEncoding=$OutputEncoding; $OutputEncoding=$utf8
$lock=$null; $session=$null; $manifest=$null; $manifestPath=$null
try {
    if ($Mode -eq 'Run') {
        $lockRoot=Join-Path $projectRoot 'results/baseline'
        $null=New-Item -ItemType Directory -Path $lockRoot -Force
        try { $lock=[IO.File]::Open((Join-Path $lockRoot '.measurement.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None) }
        catch { throw 'Another benchmark owns the project-wide measurement lock.' }
    }
    foreach ($scale in ($Factor | Select-Object -Unique)) {
        $database="${DatabasePrefix}_$scale"; Assert-Target $database
        $scaleName=if ($scale -eq 4) { 'default_scale' } else { '3x_scale' }
        $prefix=if ($Mode -eq 'Prepare') { 'prepared' } else { 'run' }
        $runDir=Join-Path $resultRoot "$scaleName/measurements/${prefix}_$runId"
        $null=New-Item -ItemType Directory -Path $runDir -Force
        $manifestPath=Join-Path $runDir 'measurements.json'
        $manifest=[ordered]@{ status='prepared_not_executed'; mode=$Mode; run_id=$runId; database=$database; scale_factor=$scale
            layer=$Layer; container=$Container; runner_sha256=(Get-FileHash -LiteralPath $PSCommandPath).Hash
            methodology_source='User-reviewed provisional cold-buffer procedure, 2026-12-02'
            official_shared_template='Not found; local JSON evidence format is provisional'
            cache_limitation='PostgreSQL restart resets shared buffers; operating-system caches are not guaranteed cleared'
            scaling_limitation='Patient IDs and encounter dates are reused; readmission self-joins can grow disproportionately'
            timeout_seconds=$TimeoutSeconds; readiness_timeout_seconds=$ReadinessTimeoutSeconds; cancellation_grace_seconds=30
            timeout_method='Client watchdog cancels this runner connection only; no PostgreSQL timeout setting changed'
            timing_method='psql statement elapsed ms, including result transfer/client handling; output discarded inside container'
            median_method='Numeric middle of exactly five successful warm timings; otherwise null'
            started_at_utc=[DateTime]::UtcNow.ToString('o'); completed_at_utc=$null
            database_metadata=$null; resources_before=$null; resources_after=$null; queries=@() }
        if ($FailFast) { $manifest['fail_fast']=$true }
        foreach ($query in $queries) {
            $queryDir=Join-Path $runDir $query.name
            $null=New-Item -ItemType Directory -Path $queryDir -Force
            foreach ($stage in @('cold','prime','warm_1','warm_2','warm_3','warm_4','warm_5','plan')) {
                [IO.File]::WriteAllText((Join-Path $queryDir "$stage.sql"),(Stage-Sql $query $database $stage),$utf8)
            }
            $manifest.queries += [ordered]@{ name=$query.name; original_file=Relative-Path $query.path; sha256=$query.sha256
                status='not_attempted'; restart=$null; cold_ms=$null; warm_timings_ms=@(); median_warm_ms=$null
                execution_plan_location=$null; stages=@(); error=$null }
        }
        Write-Json $manifestPath $manifest
        if ($Mode -eq 'Prepare') { Write-Host "Prepared without database access: $runDir"; continue }
        $manifest.resources_before=Resource-Snapshot
        $countsSql=($TableNames | ForEach-Object { "SELECT '$_' AS table_name,count(*) AS row_count FROM $SchemaName.$_" }) -join ' UNION ALL '
        $metadataSql=@"
BEGIN READ ONLY;
$(Guard-Sql $database)
SELECT json_build_object('database',current_database(),'server_version',current_setting('server_version'),
'captured_at_utc',clock_timestamp(),'size_bytes',pg_database_size(current_database()),
'table_counts',(SELECT json_object_agg(table_name,row_count) FROM ($countsSql) c),
'settings',json_build_object('shared_buffers',current_setting('shared_buffers'),'work_mem',current_setting('work_mem'),
'max_parallel_workers_per_gather',current_setting('max_parallel_workers_per_gather'),'statement_timeout',current_setting('statement_timeout'),'jit',current_setting('jit')),
'indexes',(SELECT json_agg(row_to_json(i)) FROM (SELECT indexname,indexdef FROM pg_indexes WHERE schemaname='$SchemaName' ORDER BY indexname) i),
'analyze_statistics',(SELECT json_agg(row_to_json(s)) FROM (SELECT relname,last_analyze FROM pg_stat_user_tables WHERE schemaname='$SchemaName' ORDER BY relname) s));
COMMIT;
"@
        $metadata=Control-Sql $database $metadataSql | ConvertFrom-Json
        $manifest.database_metadata=$metadata
        if ($metadata.database -ne $database) { throw 'Metadata target mismatch.' }
        if ($Layer -eq 'baseline') {
            foreach ($table in $baseCounts.Keys) {
                $multiple=if ($table -in @('encounters','diagnoses','procedures','billing')) { $scale } else { 1 }
                if ($metadata.table_counts.$table -ne ($baseCounts[$table]*$multiple)) { throw "Unexpected baseline count: $table" }
            }
            if (@($metadata.indexes).Count -ne 8 -or @($metadata.indexes | Where-Object { $_.indexdef -notlike 'CREATE UNIQUE INDEX *_pkey *' }).Count -gt 0) { throw 'Baseline index inventory changed.' }
        }
        $manifest.status='running'; Write-Json $manifestPath $manifest
        foreach ($query in $queries) {
            Assert-Unchanged $query
            $entry=@($manifest.queries | Where-Object { $_.name -eq $query.name })[0]
            $queryDir=Join-Path $runDir $query.name
            $failurePoint='restart_readiness'
            try {
                Write-Host "$database / $($query.name): verifying, restarting, waiting for readiness."
                $entry.restart=Restart-ForCold $database
                $failurePoint='open_session'
                $session=Open-Session $database
                foreach ($stage in @('cold','prime','warm_1','warm_2','warm_3','warm_4','warm_5','plan')) {
                    $failurePoint=$stage
                    Write-Host "$database / $($query.name) / $stage"
                    $sql=[IO.File]::ReadAllText((Join-Path $queryDir "$stage.sql"))
                    $stageStarted=[DateTime]::UtcNow.ToString('o')
                    try { $result=Run-Stage $session $query $stage $sql }
                    catch {
                        if (-not $FailFast) { throw }
                        $result=[ordered]@{ stage=$stage; status='execution_failed'; elapsed_ms=$null; sqlstate=$null
                            error=$_.Exception.Message; started_at_utc=$stageStarted; completed_at_utc=[DateTime]::UtcNow.ToString('o')
                            deadline_seconds=$TimeoutSeconds; client_watchdog_expired=$false }
                    }
                    if ($result.Contains('plan_json')) {
                        $planPath=Join-Path $queryDir 'explain_analyze_buffers.json'
                        [IO.File]::WriteAllText($planPath,$result.plan_json,$utf8)
                        $entry.execution_plan_location=Relative-Path $planPath
                        $result.Remove('plan_json')
                    }
                    $entry.stages += $result
                    if ($stage -eq 'cold') { $entry.cold_ms=$result.elapsed_ms }
                    if ($stage -like 'warm_*') { $entry.warm_timings_ms += $result.elapsed_ms }
                    Write-Json (Join-Path $queryDir "$stage.json") $result
                    Write-Json $manifestPath $manifest
                    Write-Host "  $($result.status); elapsed_ms=$($result.elapsed_ms); SQLSTATE=$($result.sqlstate)"
                    if ($FailFast -and $result.status -ne 'success') {
                        throw "Fail-fast: $database / $($query.name) / $stage ($($result.status)): $($result.error)"
                    }
                }
                $warm=@($entry.stages | Where-Object { $_.stage -like 'warm_*' -and $_.status -eq 'success' })
                if ($warm.Count -eq 5) { $entry.median_warm_ms=@($warm.elapsed_ms | Sort-Object)[2] }
                $entry.status=if (@($entry.stages | Where-Object { $_.status -ne 'success' }).Count -eq 0) { 'success' } else { 'completed_with_failures' }
            } catch {
                $entry.status='failed_incomplete'; $entry.error=$_.Exception.Message
                if ($FailFast) { $entry['failure_point']=$failurePoint; throw }
                Write-Host "  Pair failed: $($entry.error)"
            } finally {
                if ($FailFast) {
                    try {
                        if ($null -ne $session) {
                            $closing=$session; $session=$null
                            Close-Session $closing
                        }
                        Assert-Unchanged $query
                    } catch {
                        $entry.status='failed_incomplete'
                        $entry['cleanup_error']=$_.Exception.Message
                        throw
                    } finally { Write-Json $manifestPath $manifest }
                } else {
                    if ($null -ne $session) { Close-Session $session; $session=$null }
                    Assert-Unchanged $query
                    Write-Json $manifestPath $manifest
                }
            }
        }
        $manifest.resources_after=Resource-Snapshot
        foreach ($key in $manifest.resources_before.Keys) { if ($manifest.resources_before[$key] -ne $manifest.resources_after[$key]) { throw 'Container resource limits changed.' } }
        $manifest.status=if (@($manifest.queries | Where-Object { $_.status -ne 'success' }).Count -eq 0) { 'success' } else { 'completed_with_failures' }
        $manifest.completed_at_utc=[DateTime]::UtcNow.ToString('o')
        Write-Json $manifestPath $manifest
        Write-Host "$database complete: $($manifest.status). Evidence: $runDir"
    }
} catch {
    if ($null -ne $manifest) {
        $manifest.status='failed_incomplete'; $manifest['error']=$_.Exception.Message
        if ($FailFast) {
            $manifest.completed_at_utc=[DateTime]::UtcNow.ToString('o')
            foreach ($partial in $manifest.queries) {
                if ($partial.status -eq 'not_attempted' -and $partial.stages.Count -gt 0) { $partial.status='failed_incomplete' }
                $warm=@($partial.stages | Where-Object { $_.stage -like 'warm_*' -and $_.status -eq 'success' })
                $partial['successful_warm_sample_count']=$warm.Count
                if ($warm.Count -eq 5) { $partial.median_warm_ms=@($warm.elapsed_ms | Sort-Object)[2] }
                foreach ($remaining in @('cold','prime','warm_1','warm_2','warm_3','warm_4','warm_5','plan')) {
                    if (@($partial.stages | Where-Object { $_.stage -eq $remaining }).Count -eq 0) {
                        $unattempted=[ordered]@{ stage=$remaining; status='not_attempted'; elapsed_ms=$null; sqlstate=$null
                            error='Run stopped before this stage'; started_at_utc=$null; completed_at_utc=$null
                            deadline_seconds=$TimeoutSeconds; client_watchdog_expired=$false }
                        $partial.stages += $unattempted
                        Write-Json (Join-Path (Join-Path $runDir $partial.name) "$remaining.json") $unattempted
                    }
                }
            }
        }
        Write-Json $manifestPath $manifest
    }
    throw
} finally {
    if ($null -ne $session) { Close-Session $session }
    if ($null -ne $lock) { $lock.Dispose() }
    $OutputEncoding=$savedOutputEncoding
}
