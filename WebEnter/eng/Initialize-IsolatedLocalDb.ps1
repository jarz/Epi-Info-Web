[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^EpiSurveyApiTest_[0-9a-f]{12}$')]
    [string]$Instance
)

$ErrorActionPreference = 'Stop'

function Invoke-LocalDb([string[]]$arguments) {
    try {
        $ErrorActionPreference = 'Continue'
        $output = @(& SqlLocalDB.exe @arguments 2>&1)
        $exitCode = $LASTEXITCODE
    }
    finally { $ErrorActionPreference = 'Stop' }
    [pscustomobject]@{
        ExitCode = $exitCode
        Output = @($output | ForEach-Object { $_.ToString() })
    }
}

$existing = Invoke-LocalDb @('info')
if ($existing.ExitCode -ne 0) {
    $existing.Output | ForEach-Object { Write-Output $_ }
    throw "Could not enumerate LocalDB instances ($($existing.ExitCode))."
}
if ($existing.Output -contains $Instance) { throw "Refusing to reuse existing LocalDB instance $Instance." }

for ($attempt = 1; $attempt -le 3; $attempt++) {
    $create = Invoke-LocalDb @('create', $Instance)
    $create.Output | ForEach-Object { Write-Output $_ }
    if ($create.ExitCode -eq 0) { return }
    Write-Output "LocalDB create attempt $attempt failed ($($create.ExitCode))."

    $remaining = Invoke-LocalDb @('info')
    if ($remaining.ExitCode -ne 0) {
        $remaining.Output | ForEach-Object { Write-Output $_ }
        throw "Could not check for an incomplete LocalDB instance $Instance ($($remaining.ExitCode))."
    }
    if ($remaining.Output -contains $Instance) {
        $delete = Invoke-LocalDb @('delete', $Instance)
        $delete.Output | ForEach-Object { Write-Output $_ }
        if ($delete.ExitCode -ne 0) {
            throw "Could not remove the incomplete LocalDB instance $Instance ($($delete.ExitCode))."
        }
    }
    if ($attempt -lt 3) { Start-Sleep -Seconds $attempt }
}
throw "Could not create the isolated LocalDB instance after 3 attempts ($($create.ExitCode))."
