<# Offline orchestration tests. Extract the production try/catch/finally AST,
   replace all external operations with doubles, and run in temporary child
   processes to verify real exit codes. Never invoke the runner entry point. #>
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$runner=Join-Path $root 'scripts/run_measurements.ps1'
$tokens=$null; $errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($runner,[ref]$tokens,[ref]$errors)
if ($errors.Count) { throw ($errors | Out-String) }
$functions=foreach ($name in @('Write-Json','Relative-Path','Assert-Target','Read-Query','Assert-Unchanged','Guard-Sql','Stage-Sql')) {
    $definition=$ast.Find({ param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    },$true)
    if ($null -eq $definition) { throw "Missing function: $name" }
    $definition.Extent.Text
}
$flow=@($ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.TryStatementAst] })[-1].Extent.Text
$fixture=@'
param([string]$CaseRoot,[string]$Scenario,[string]$Enabled)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$FailFast=$Enabled -eq 'yes'
# This is neither Run nor Prepare: only the extracted orchestration is used.
# Docker, SQL, readiness, sessions and stage execution are all test doubles.
$Mode='OfflineTest'; $Layer='reporting'; $Factor=@(4,12)
$DatabasePrefix='healthtech_reporting'; $SchemaName='reporting'; $TableNames=@('fake_table')
$Container='offline_double'; $TimeoutSeconds=120; $ReadinessTimeoutSeconds=90
$projectRoot=$CaseRoot; $resultRoot=Join-Path $CaseRoot 'reporting'
$runId='offline_fixture'; $utf8=New-Object System.Text.UTF8Encoding($false)
$savedOutputEncoding=$OutputEncoding
$lock=$null; $session=$null; $manifest=$null; $manifestPath=$null
$null=New-Item -ItemType Directory -Path $CaseRoot -Force
$queries=@(foreach ($name in @('q1','q2')) {
    $path=Join-Path $CaseRoot "$name.sql"
    [IO.File]::WriteAllText($path,'SELECT 1;',$utf8)
    Read-Query (Get-Item -LiteralPath $path)
})
function Trace([string]$Event) { Add-Content -LiteralPath (Join-Path $CaseRoot 'calls.txt') -Value $Event }
function Resource-Snapshot { return [ordered]@{ cpu_nano_units=1; memory_bytes=1; shared_memory_bytes=1 } }
function Control-Sql([string]$Database,[string]$Sql) {
    Trace "metadata:$Database"
    if ($Scenario -eq 'metadata') { throw 'Mock identity/preflight failure' }
    return ('{"database":"'+$Database+'"}')
}
function Restart-ForCold([string]$Database) {
    Trace "restart:$Database"
    if ($Scenario -eq 'readiness') { throw 'Mock readiness timeout' }
    if ($Scenario -eq 'restart') { throw 'Mock container restart failure' }
    return [ordered]@{ readiness_attempts=1 }
}
function Open-Session([string]$Database) {
    Trace "open:$Database"
    if ($Scenario -eq 'open') { throw 'Mock session startup failure' }
    return [pscustomobject]@{ Database=$Database }
}
function Close-Session($Session) {
    Trace 'close'
    if ($Scenario -eq 'cleanup') { throw 'Mock cleanup failure' }
}
function Run-Stage($Session,$Query,[string]$Name,[string]$Sql) {
    Trace "$($Session.Database):$($Query.name):$Name"
    if ($Scenario -eq 'session' -and $Name -eq 'cold') { throw 'Mock session execution exception' }
    $status='success'; $elapsed=10.0; $error=$null
    if ($Scenario -eq $Name) { $status='sql_error'; $elapsed=$null; $error='Mock SQL failure' }
    if ($Scenario -eq 'timeout' -and $Name -eq 'cold') { $status='timeout'; $elapsed=$null; $error='Mock execution deadline exceeded' }
    if ($Scenario -eq 'cancellation' -and $Name -eq 'cold') { $status='cancellation_failed'; $elapsed=$null; $error='Mock cancellation failure' }
    if ($Name -eq 'prime' -or $Name -eq 'plan') { $elapsed=$null }
    $result=[ordered]@{ stage=$Name; status=$status; elapsed_ms=$elapsed; sqlstate=$null; error=$error
        started_at_utc=[DateTime]::UtcNow.ToString('o'); completed_at_utc=[DateTime]::UtcNow.ToString('o')
        client_watchdog_expired=($Scenario -in @('timeout','cancellation')) }
    if ($Name -eq 'plan' -and $status -eq 'success') { $result['plan_json']='[{"Plan":{"Actual Rows":1,"Shared Hit Blocks":1},"Execution Time":1}]' }
    return $result
}
'@
$temporary=Join-Path ([IO.Path]::GetTempPath()) ('de04_fail_fast_'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $temporary
$script:checks=0
function Assert-Test([bool]$Condition,[string]$Message) {
    if (-not $Condition) { throw $Message }
    $script:checks++
}
try {
    $fixturePath=Join-Path $temporary 'fixture.ps1'
    # Functions precede setup because setup calls the production Read-Query.
    $paramEnd=$fixture.IndexOf("`n")
    $text=$fixture.Substring(0,$paramEnd)+"`n"+($functions -join "`n")+"`n"+$fixture.Substring($paramEnd+1)+"`n"+$flow
    [IO.File]::WriteAllText($fixturePath,$text)
    foreach ($scenario in @('cold','prime','warm_1','warm_3','plan','timeout','readiness','restart','open','session','cancellation','metadata','cleanup','success','legacy')) {
        $caseRoot=Join-Path $temporary $scenario
        $enabled=if ($scenario -eq 'legacy') { 'no' } else { 'yes' }
        $fault=if ($scenario -eq 'legacy') { 'cold' } else { $scenario }
        $preference=$ErrorActionPreference
        try {
            $ErrorActionPreference='Continue'
            $output=@(& powershell.exe -NoProfile -File $fixturePath -CaseRoot $caseRoot -Scenario $fault -Enabled $enabled 2>&1)
            $code=$LASTEXITCODE
        } finally { $ErrorActionPreference=$preference }
        $manifestPath=Join-Path $caseRoot 'reporting/default_scale/measurements/run_offline_fixture/measurements.json'
        Assert-Test (Test-Path -LiteralPath $manifestPath) "$scenario missing partial manifest: $output"
        $manifest=Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
        $calls=@(Get-Content -LiteralPath (Join-Path $caseRoot 'calls.txt'))
        $first=$manifest.queries[0]
        if ($scenario -in @('success','legacy')) {
            Assert-Test ($code -eq 0) "$scenario exit $code : $output"
            Assert-Test (@($calls | Where-Object { $_ -match ':q[12]:' }).Count -eq 32) "$scenario did not execute both queries and scales"
            Assert-Test ($first.median_warm_ms -eq 10) "$scenario incorrect full median"
            Assert-Test ($manifest.status -eq $(if ($scenario -eq 'legacy') { 'completed_with_failures' } else { 'success' })) "$scenario wrong status"
            if ($scenario -eq 'legacy') { Assert-Test ($manifest.psobject.Properties.Name -notcontains 'fail_fast') 'Legacy evidence changed' }
            continue
        }
        Assert-Test ($code -ne 0) "$scenario must return non-zero"
        Assert-Test ($manifest.status -eq 'failed_incomplete' -and $null -ne $manifest.completed_at_utc) "$scenario not finalized"
        Assert-Test ($manifest.database -eq 'healthtech_reporting_4' -and $manifest.run_id -eq 'offline_fixture') "$scenario lost run identity"
        Assert-Test ($first.sha256 -eq (Get-FileHash (Join-Path $caseRoot 'q1.sql')).Hash) "$scenario lost query hash"
        if ($scenario -ne 'metadata') { Assert-Test ($manifest.database_metadata.database -eq 'healthtech_reporting_4') "$scenario lost verified identity" }
        Assert-Test (@($calls | Where-Object { $_ -match ':q2:|healthtech_reporting_12' }).Count -eq 0) "$scenario executed a subsequent query or scale"
        Assert-Test ($manifest.queries[1].status -eq 'not_attempted') "$scenario next query incorrectly marked"
        Assert-Test (@($manifest.queries[1].stages | Where-Object { $_.status -eq 'not_attempted' }).Count -eq 8) "$scenario next query stages missing"
        Assert-Test ($first.stages.Count -eq 8) "$scenario missing stage evidence"
        foreach ($stage in $first.stages) {
            $path=Join-Path (Split-Path $manifestPath -Parent) "q1/$($stage.stage).json"
            Assert-Test (Test-Path -LiteralPath $path) "$scenario missing $($stage.stage) JSON"
            $saved=Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
            Assert-Test ($saved.status -eq $stage.status) "$scenario stage/manifest mismatch"
        }
        $expected= switch ($scenario) {
            'cold' { 1 }; 'prime' { 2 }; 'warm_1' { 3 }; 'warm_3' { 5 }; 'plan' { 8 }
            'timeout' { 1 }; 'session' { 1 }; 'cancellation' { 1 }; 'cleanup' { 8 }; default { 0 }
        }
        Assert-Test (@($calls | Where-Object { $_ -match ':q1:' }).Count -eq $expected) "$scenario continued after failure"
        Assert-Test (@($first.stages | Where-Object { $_.status -eq 'not_attempted' }).Count -eq (8-$expected)) "$scenario wrong unattempted stages"
        if ($scenario -in @('plan','cleanup')) {
            Assert-Test ($first.median_warm_ms -eq 10 -and $first.successful_warm_sample_count -eq 5) "$scenario lost five valid warm samples"
        } else { Assert-Test ($null -eq $first.median_warm_ms) "$scenario fabricated incomplete median" }
        if ($scenario -eq 'warm_3') {
            Assert-Test ($first.successful_warm_sample_count -eq 2) 'Lost first two warm samples'
            Assert-Test ($first.warm_timings_ms.Count -eq 3 -and $first.warm_timings_ms[0] -eq 10 -and $first.warm_timings_ms[1] -eq 10 -and $null -eq $first.warm_timings_ms[2]) 'Partial warm timings not preserved'
        }
        if ($scenario -eq 'timeout') { Assert-Test ($first.stages[0].status -eq 'timeout' -and $first.stages[0].client_watchdog_expired) 'Timeout evidence lost' }
        if ($scenario -in @('readiness','restart','open')) { Assert-Test (@($calls | Where-Object { $_ -match ':q1:' }).Count -eq 0) 'Query executed after setup failure' }
    }
    # Exercise the real watchdog cancellation-failure branch as well as the
    # orchestration doubles above. The fake stream never returns a SQL result;
    # a zero test-only deadline immediately enters cancellation. No SQL runs.
    foreach ($name in @('Assert-Unchanged','Run-Stage')) {
        $definition=$ast.Find({ param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
        },$true)
        . ([scriptblock]::Create($definition.Extent.Text))
    }
    function Control-Sql { throw 'Mock cancellation control failure' }
    $pending=New-Object psobject
    $pending | Add-Member ScriptMethod Wait { param($milliseconds) return $false }
    $writer=New-Object IO.StringWriter
    $session=[pscustomobject]@{ Broken=$false; Pending=$pending; App='offline'; Database='healthtech_reporting_4'
        Process=[pscustomobject]@{ StandardInput=$writer } }
    $query=[pscustomobject]@{ path=$runner; sha256=(Get-FileHash $runner).Hash; name='offline' }
    $TimeoutSeconds=0; $FailFast=$true
    $result=Run-Stage $session $query 'cold' 'offline dummy input'
    Assert-Test ($result.status -eq 'cancellation_failed' -and $result.client_watchdog_expired) 'Actual cancellation branch lost timeout evidence'
    Assert-Test ($null -eq $result.elapsed_ms -and $null -ne $result.completed_at_utc -and $session.Broken) 'Actual cancellation branch fabricated a timing or lost completion'
    $FailFast=$false; $session.Broken=$false; $thrown=$false
    try { $null=Run-Stage $session $query 'cold' 'offline dummy input' } catch { $thrown=$true }
    Assert-Test $thrown 'Default cancellation exception behaviour changed'
    $writer.Dispose()
    Write-Output "PASS: $script:checks fail-fast offline checks across 15 subprocess scenarios and the production cancellation branch."
} finally {
    # Delete only this test's verified temporary directory.
    $resolved=[IO.Path]::GetFullPath($temporary)
    $tempRoot=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
    if (-not $resolved.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase) -or
        [IO.Path]::GetFileName($resolved) -notlike 'de04_fail_fast_*') { throw 'Unsafe test cleanup path' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
