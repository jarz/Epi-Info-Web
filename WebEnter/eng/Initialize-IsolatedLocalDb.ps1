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
    $failure = if ($exitCode -ne 0) {
        "$exitCode"
    } elseif ($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }) {
        'reported an error on stderr despite exit code 0'
    }
    [pscustomobject]@{
        Failure = $failure
        Output = @($output | ForEach-Object { $_.ToString() })
    }
}

$existing = Invoke-LocalDb @('info')
if ($existing.Failure) {
    $existing.Output | ForEach-Object { Write-Output $_ }
    throw "Could not enumerate LocalDB instances ($($existing.Failure))."
}
if ($existing.Output -contains $Instance) { throw "Refusing to reuse existing LocalDB instance $Instance." }

for ($attempt = 1; $attempt -le 3; $attempt++) {
    $operation = 'create'
    $result = Invoke-LocalDb @($operation, $Instance)
    $result.Output | ForEach-Object { Write-Output $_ }
    if (-not $result.Failure) {
        $operation = 'start'
        $result = Invoke-LocalDb @($operation, $Instance)
        $result.Output | ForEach-Object { Write-Output $_ }
        if (-not $result.Failure) { return }
    }
    Write-Output "LocalDB $operation attempt $attempt failed ($($result.Failure))."

    $remaining = Invoke-LocalDb @('info')
    if ($remaining.Failure) {
        $remaining.Output | ForEach-Object { Write-Output $_ }
        throw "Could not check for an incomplete LocalDB instance $Instance ($($remaining.Failure))."
    }
    if ($remaining.Output -contains $Instance) {
        $delete = Invoke-LocalDb @('delete', $Instance)
        $delete.Output | ForEach-Object { Write-Output $_ }
        if ($delete.Failure) {
            throw "Could not remove the incomplete LocalDB instance $Instance ($($delete.Failure))."
        }
    }
    if ($attempt -lt 3) { Start-Sleep -Seconds $attempt }
}
throw "Could not $operation the isolated LocalDB instance after 3 attempts ($($result.Failure))."
