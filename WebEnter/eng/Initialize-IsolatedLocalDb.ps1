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
$instanceDirectory = Join-Path $env:LOCALAPPDATA "Microsoft\Microsoft SQL Server Local DB\Instances\$Instance"
if ($existing.Output -contains $Instance -or (Test-Path -LiteralPath $instanceDirectory)) {
    throw "Refusing to reuse existing LocalDB instance or files for $Instance."
}
$engineLog = Join-Path $instanceDirectory 'error.log'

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

    try {
        if (Test-Path -LiteralPath $engineLog -PathType Leaf) {
            Write-Output "LocalDB engine log for attempt ${attempt} (last 30 lines):"
            Get-Content -LiteralPath $engineLog -Tail 30
        } else {
            Write-Output "LocalDB did not write an engine log for attempt $attempt."
        }
    }
    catch [System.Management.Automation.ItemNotFoundException], [System.UnauthorizedAccessException], [System.IO.IOException] {
        Write-Output "Could not read the LocalDB engine log for attempt ${attempt}: $($_.Exception.Message)"
    }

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
    # SqlLocalDB delete can leave files behind. Retry with a clean instance directory.
    if (Test-Path -LiteralPath $instanceDirectory) {
        Remove-Item -LiteralPath $instanceDirectory -Recurse -Force
    }
    if ($attempt -lt 3) { Start-Sleep -Seconds $attempt }
}
throw "Could not $operation the isolated LocalDB instance after 3 attempts ($($result.Failure))."
