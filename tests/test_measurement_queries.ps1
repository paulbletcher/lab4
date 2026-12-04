<# Phase 7 offline parser/stage tests. No runner entry point, Docker or database.
   Run: powershell -NoProfile -File tests/test_measurement_queries.ps1 #>
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$runner=Join-Path $root 'scripts/run_measurements.ps1'
$tokens=$null; $parseErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($runner,[ref]$tokens,[ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
# Load only pure functions from the production AST. Never dot-source the runner.
foreach ($name in @('Read-Query','Assert-Target','Guard-Sql','Stage-Sql')) {
    $definition=$ast.Find({ param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    },$true)
    if ($null -eq $definition) { throw "Missing production function: $name" }
    . ([scriptblock]::Create($definition.Extent.Text))
}
$script:checks=0
function Assert-Test([bool]$Condition,[string]$Message) {
    if (-not $Condition) { throw $Message }
    $script:checks++
}
$queryFiles=@(Get-ChildItem (Join-Path $root 'sql/02_baseline_queries') -Filter '*.sql')
$queryFiles+=@(Get-ChildItem (Join-Path $root 'sql/07_reporting_queries') -Filter '*.sql')
$hashes=@{}
foreach ($file in $queryFiles) { $hashes[$file.FullName]=(Get-FileHash -LiteralPath $file.FullName).Hash }
foreach ($Layer in @('baseline','reporting')) {
    $directory=if ($Layer -eq 'baseline') { 'sql/02_baseline_queries' } else { 'sql/07_reporting_queries' }
    foreach ($file in Get-ChildItem (Join-Path $root $directory) -Filter '*.sql') {
        $query=Read-Query $file
        $text=[IO.File]::ReadAllText($file.FullName)
        $expected=if ($Layer -eq 'baseline') {
            [regex]::Match($text,'(?is)\bBEGIN\s+TRANSACTION\s+READ\s+ONLY\s*;(?<body>.*?)\bCOMMIT\s*;\s*\z').Groups['body'].Value
        } else { $text }
        Assert-Test ($query.statement -ceq $expected) "Statement changed: $($file.Name)"
        foreach ($stage in @('cold','prime','warm_1','warm_2','warm_3','warm_4','warm_5','plan')) {
            $database=if ($Layer -eq 'baseline') { 'healthtech_bench_4' } else { 'healthtech_reporting_4' }
            $generated=Stage-Sql $query $database $stage
            Assert-Test ($generated.Contains('BEGIN TRANSACTION READ ONLY;') -and $generated.Contains($expected)) 'Missing read-only transaction or unchanged statement'
            Assert-Test ($generated.Contains('EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)') -eq ($stage -eq 'plan')) 'Plan format changed'
            $timed=$stage -eq 'cold' -or $stage -like 'warm_*'
            Assert-Test ($generated.Contains('\timing on') -eq $timed) 'Timing methodology changed'
            Assert-Test ($generated.Contains('\o /dev/null') -eq ($stage -ne 'plan')) 'Output handling changed'
        }
    }
}
$Layer='reporting'
$temporary=[IO.Path]::GetTempFileName()
try {
    foreach ($valid in @('SELECT 1;', "SELECT ';', 'DELETE', 'it''s safe'; -- trailing comment",
                         'WITH x AS (SELECT 1 AS n) SELECT n FROM x;',
                         "-- preface`nBEGIN TRANSACTION READ ONLY; SELECT 1; COMMIT;")) {
        [IO.File]::WriteAllText($temporary,$valid)
        $null=Read-Query (Get-Item -LiteralPath $temporary)
        Assert-Test $true 'Valid query rejected'
    }
    $invalid=@(
        'SELECT 1; SELECT 2;', 'SELECT 1;;', 'SELECT 1',
        'INSERT INTO reporting.x VALUES (1);', 'UPDATE reporting.x SET x=1;',
        'DELETE FROM reporting.x;', 'MERGE INTO reporting.x USING reporting.y ON true WHEN MATCHED THEN DELETE;',
        'CREATE TABLE x(n integer);', 'DROP TABLE reporting.x;', 'ALTER TABLE reporting.x ADD x integer;',
        'TRUNCATE reporting.x;', 'COPY reporting.x TO PROGRAM ''cmd'';',
        'SELECT 1 INTO reporting.x;', 'WITH x AS (DELETE FROM reporting.x RETURNING *) SELECT * FROM x;',
        'WITH x AS (UPDATE reporting.x SET n=1 RETURNING *) SELECT * FROM x;',
        'SELECT * FROM reporting.x FOR UPDATE;', 'SELECT * FROM reporting.x FOR SHARE;',
        'SELECT pg_advisory_lock(1);', 'SELECT set_config(''transaction_read_only'',''off'',false);',
        'SELECT nextval(''x'');', 'SELECT pg_read_file(''x'');', 'SELECT public.count(1);',
        'SELECT 1 \gexec', "SELECT 1;`n\! echo unsafe", 'SELECT :variable;',
        'SELECT $tag$unsafe$tag$;', 'SELECT "unapproved_identifier" FROM reporting.x;',
        'SELECT ''unterminated;', 'SELECT 1 /* unsupported comment */;',
        'SELECT 1/**/; DELETE FROM reporting.x;', 'SELECT U&''unsafe\0061'';',
        'BEGIN; SELECT 1; COMMIT;',
        'BEGIN TRANSACTION READ ONLY; SELECT 1; COMMIT; SELECT 2;',
        'BEGIN TRANSACTION READ ONLY; SELECT 1; SELECT 2; COMMIT;'
    )
    foreach ($sql in $invalid) {
        [IO.File]::WriteAllText($temporary,$sql)
        $rejected=$false
        try { $null=Read-Query (Get-Item -LiteralPath $temporary) } catch { $rejected=$true }
        Assert-Test $rejected "Unsafe query accepted: $sql"
    }
    $Layer='baseline'
    [IO.File]::WriteAllText($temporary,'SELECT 1;')
    $rejected=$false
    try { $null=Read-Query (Get-Item -LiteralPath $temporary) } catch { $rejected=$true }
    Assert-Test $rejected 'Baseline transaction contract changed'
} finally { Remove-Item -LiteralPath $temporary }
foreach ($database in @('healthtech_bench_4','healthtech_bench_12','healthtech_reporting_4','healthtech_reporting_12')) {
    Assert-Target $database
    Assert-Test $true 'Approved measurement target rejected'
}
foreach ($database in @('healthtech','healthtech_reporting','postgres','healthtech_bench_5','healthtech_reporting_4; DROP DATABASE x')) {
    $rejected=$false
    try { Assert-Target $database } catch { $rejected=$true }
    Assert-Test $rejected 'Unsafe measurement target accepted'
}
foreach ($file in $queryFiles) {
    Assert-Test ((Get-FileHash -LiteralPath $file.FullName).Hash -eq $hashes[$file.FullName]) 'Query file modified'
}
Write-Output "PASS: $script:checks offline parser, stage-generation, target and query-preservation checks."
