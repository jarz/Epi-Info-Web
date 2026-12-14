$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$pinMapPath = Join-Path $PSScriptRoot 'database-schema-pins.json'
$historyMapPath = Join-Path $PSScriptRoot 'database-history-import-map.txt'
$exportScript = Join-Path $PSScriptRoot 'Export-DatabaseSchema.ps1'
$pinMap = Get-Content -LiteralPath $pinMapPath -Raw | ConvertFrom-Json
$pins = @($pinMap.pins)
$historyMappings = @(Get-Content -LiteralPath $historyMapPath |
    Where-Object { $_ -and $_ -notmatch '^\s*#' } |
    ForEach-Object {
        $columns = $_ -split '\s+'
        if ($columns.Count -ne 3) { throw "Invalid database history mapping row: $_" }
        [pscustomobject]@{
            SourceRevision = $columns[0]
            ImportedRevision = $columns[1]
            SourceTree = $columns[2]
        }
    })
if ($pins.Count -ne 3) { throw "Expected three preserved database schema pins; found $($pins.Count)." }
if ($historyMappings.Count -ne 20) { throw "Expected 20 imported database commits; found $($historyMappings.Count)." }
if (@($pins.sourceRevision | Select-Object -Unique).Count -ne $pins.Count) {
    throw 'Database schema source revisions must be unique.'
}
if (@($pins.importedRevision | Select-Object -Unique).Count -ne $pins.Count) {
    throw 'Imported database revisions must be unique.'
}
if (@($historyMappings.SourceRevision | Select-Object -Unique).Count -ne $historyMappings.Count -or
    @($historyMappings.ImportedRevision | Select-Object -Unique).Count -ne $historyMappings.Count) {
    throw 'Database history source and imported revisions must be unique.'
}

$git = Get-Command git.exe -ErrorAction SilentlyContinue
if (-not $git) { throw 'Git is required to verify imported database history.' }
foreach ($mapping in $historyMappings) {
    & $git.Source -C $root cat-file -e $mapping.ImportedRevision
    if ($LASTEXITCODE -ne 0) { throw "Imported database revision is unavailable: $($mapping.ImportedRevision)" }
    & $git.Source -C $root merge-base --is-ancestor $mapping.ImportedRevision HEAD
    if ($LASTEXITCODE -ne 0) { throw "Imported database revision is not reachable from HEAD: $($mapping.ImportedRevision)" }
    $tree = & $git.Source -C $root rev-parse "$($mapping.ImportedRevision):Database"
    if ($LASTEXITCODE -ne 0 -or $tree -cne $mapping.SourceTree) {
        throw "Imported database tree mismatch for source revision $($mapping.SourceRevision)."
    }
}
foreach ($pin in $pins) {
    $mapping = @($historyMappings | Where-Object {
        $_.SourceRevision -ceq $pin.sourceRevision -and
        $_.ImportedRevision -ceq $pin.importedRevision -and
        $_.SourceTree -ceq $pin.sourceTree
    })
    if ($mapping.Count -ne 1) {
        throw "Database schema pin is not backed by exactly one history map entry: $($pin.sourceRevision)."
    }
    $sqlTree = & $git.Source -C $root rev-parse "$($pin.importedRevision):Database/EpiInfo.Database.EIWeb"
    if ($LASTEXITCODE -ne 0 -or $sqlTree -cne $pin.sqlProjectTree) {
        throw "Imported SQL project tree mismatch for schema pin $($pin.sourceRevision)."
    }
}
if ($pins[0].sqlProjectTree -cne $pins[1].sqlProjectTree -or
    $pins[0].sqlProjectTree -ceq $pins[2].sqlProjectTree) {
    throw 'Web Enter and Web Survey must retain the shared newer schema, distinct from the historical Survey API schema.'
}

foreach ($workflow in @('web-survey-synthetic.yml', 'survey-api-synthetic.yml')) {
    $path = Join-Path $root ".github\workflows\$workflow"
    $matches = [regex]::Matches((Get-Content -LiteralPath $path -Raw), '-SourceRevision\s+([0-9a-f]{40})')
    if ($matches.Count -ne 1 -or $matches[0].Groups[1].Value -cne $pins[1].sourceRevision) {
        throw "$workflow must export the mapped Web Survey and Survey API schema revision."
    }
}

$temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) "database-schema-pins-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $temporaryRoot | Out-Null
try {
    foreach ($pin in $pins) {
        $destination = Join-Path $temporaryRoot $pin.sourceRevision
        $export = & $exportScript -SourceRevision $pin.sourceRevision -Destination $destination
        if ($export.ImportedRevision -cne $pin.importedRevision -or
            $export.SourceTree -cne $pin.sourceTree -or
            $export.SqlProjectTree -cne $pin.sqlProjectTree) {
            throw "Database schema mapping returned unexpected provenance for $($pin.sourceRevision)."
        }
        $solution = Join-Path $destination 'EpiInfo.Database.EIWeb\EpiInfo.Database.EIWeb.sln'
        if (-not (Test-Path -LiteralPath $solution -PathType Leaf)) {
            throw "Mapped database solution was not exported for $($pin.sourceRevision)."
        }
        Write-Output "$($pin.consumer): $($pin.sourceRevision) -> $($pin.importedRevision)"
    }

    $unknownDestination = Join-Path $temporaryRoot 'unknown'
    try {
        $null = & $exportScript -SourceRevision '0000000000000000000000000000000000000000' -Destination $unknownDestination
        throw 'Unknown database schema revisions must be rejected.'
    } catch {
        if ($_.Exception.Message -notmatch 'Unknown Database-Web source revision') { throw }
    }
} finally {
    Remove-Item -LiteralPath $temporaryRoot -Recurse -Force
}

Write-Output 'Database schema pin mapping checks passed.'
