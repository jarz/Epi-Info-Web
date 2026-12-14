[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$SourceRevision,
    [Parameter(Mandatory)]
    [string]$Destination
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$pinMapPath = Join-Path $PSScriptRoot 'database-schema-pins.json'
if (-not (Test-Path -LiteralPath $pinMapPath -PathType Leaf)) {
    throw "Database schema pin map was not found: $pinMapPath"
}

$pinMap = Get-Content -LiteralPath $pinMapPath -Raw | ConvertFrom-Json
$pin = @($pinMap.pins | Where-Object { $_.sourceRevision -ceq $SourceRevision })
if ($pin.Count -ne 1) {
    throw "Unknown Database-Web source revision '$SourceRevision'. Add an explicit verified mapping to $pinMapPath."
}
$pin = $pin[0]

$git = Get-Command git.exe -ErrorAction SilentlyContinue
if (-not $git) { throw 'Git is required to export a mapped database schema.' }
$null = & $git.Source -C $root cat-file -e $pin.importedRevision
if ($LASTEXITCODE -ne 0) { throw "Imported database revision is unavailable: $($pin.importedRevision)" }
& $git.Source -C $root merge-base --is-ancestor $pin.importedRevision HEAD
if ($LASTEXITCODE -ne 0) { throw "Imported database revision is not reachable from HEAD: $($pin.importedRevision)" }

$databaseTree = & $git.Source -C $root rev-parse "$($pin.importedRevision):Database"
if ($LASTEXITCODE -ne 0 -or $databaseTree -cne $pin.sourceTree) {
    throw "Imported database tree does not match source tree $($pin.sourceTree) for revision $SourceRevision."
}
$sqlProjectTree = & $git.Source -C $root rev-parse "$($pin.importedRevision):Database/EpiInfo.Database.EIWeb"
if ($LASTEXITCODE -ne 0 -or $sqlProjectTree -cne $pin.sqlProjectTree) {
    throw "Imported SQL project tree does not match source tree $($pin.sqlProjectTree) for revision $SourceRevision."
}

$destinationPath = [IO.Path]::GetFullPath($Destination)
if (Test-Path -LiteralPath $destinationPath) {
    if (@(Get-ChildItem -LiteralPath $destinationPath -Force).Count -gt 0) {
        throw "Database schema export destination must be empty: $destinationPath"
    }
} else {
    New-Item -ItemType Directory -Path $destinationPath -Force | Out-Null
}

$archivePath = Join-Path ([IO.Path]::GetTempPath()) "database-schema-$([guid]::NewGuid().ToString('N')).zip"
try {
    & $git.Source -C $root archive --format=zip "--output=$archivePath" "$($pin.importedRevision):Database"
    if ($LASTEXITCODE -ne 0) { throw "Could not archive imported database revision $($pin.importedRevision)." }
    Expand-Archive -LiteralPath $archivePath -DestinationPath $destinationPath
} finally {
    if (Test-Path -LiteralPath $archivePath) {
        Remove-Item -LiteralPath $archivePath -Force
    }
}

$solution = Join-Path $destinationPath 'EpiInfo.Database.EIWeb\EpiInfo.Database.EIWeb.sln'
if (-not (Test-Path -LiteralPath $solution -PathType Leaf)) {
    throw "Exported database schema is missing its solution: $solution"
}

[pscustomobject]@{
    SourceRevision = $SourceRevision
    ImportedRevision = $pin.importedRevision
    SourceTree = $pin.sourceTree
    SqlProjectTree = $pin.sqlProjectTree
    Consumer = $pin.consumer
    Destination = $destinationPath
}
