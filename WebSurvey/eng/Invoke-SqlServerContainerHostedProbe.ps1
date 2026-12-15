[CmdletBinding()]
param(
    [ValidateRange(1024, 65535)]
    [int]$HttpsPort = 44300,
    [string]$SurveyApiDirectory
)

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this script with Windows PowerShell (powershell.exe).'
}
$docker = Get-Command docker.exe -ErrorAction Stop
$serverOs = & $docker.Source version --format '{{.Server.Os}}'
if ($LASTEXITCODE -ne 0 -or $serverOs -ne 'linux') {
    throw 'A running Docker Linux-container engine is required.'
}

$name = 'epi-survey-probe-' + [guid]::NewGuid().ToString('N')
$previousPassword = [Environment]::GetEnvironmentVariable('MSSQL_SA_PASSWORD', 'Process')
$previousConnection = [Environment]::GetEnvironmentVariable('EPI_SYNTHETIC_SQL_CONNECTION', 'Process')
$containerId = $null
try {
    $bytes = New-Object byte[] 24
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    $password = 'Aa1!' + [BitConverter]::ToString($bytes).Replace('-', '')
    $env:MSSQL_SA_PASSWORD = $password
    $created = @(& $docker.Source create --name $name --publish '127.0.0.1::1433' `
        --env ACCEPT_EULA=Y --env MSSQL_PID=Developer --env MSSQL_SA_PASSWORD `
        'mcr.microsoft.com/mssql/server:2022-latest')
    if ($LASTEXITCODE -ne 0 -or $created.Count -ne 1 -or $created[0] -notmatch '^[0-9a-f]{64}$') {
        throw 'Could not create the disposable SQL Server container.'
    }
    $containerId = $created[0]
    [void](& $docker.Source start $containerId)
    if ($LASTEXITCODE -ne 0) { throw 'Could not start the disposable SQL Server container.' }
    $portMapping = @(& $docker.Source port $containerId '1433/tcp')
    if ($LASTEXITCODE -ne 0 -or $portMapping.Count -ne 1 -or $portMapping[0] -notmatch '^127\.0\.0\.1:(\d+)$') {
        throw 'The SQL Server container did not expose a loopback-only random port.'
    }
    $builder = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
    $builder['Data Source'] = "127.0.0.1,$($Matches[1])"
    $builder['Initial Catalog'] = 'master'
    $builder['User ID'] = 'sa'
    $builder['Password'] = $password
    $builder['TrustServerCertificate'] = $true
    $builder['Connect Timeout'] = 2
    $env:EPI_SYNTHETIC_SQL_CONNECTION = $builder.get_ConnectionString()

    $ready = $false
    $deadline = (Get-Date).AddMinutes(3)
    while ((Get-Date) -lt $deadline) {
        $connection = New-Object System.Data.SqlClient.SqlConnection ($builder.get_ConnectionString())
        try {
            $connection.Open()
            $ready = $true
            break
        }
        catch [System.Data.SqlClient.SqlException] {
            Start-Sleep -Seconds 2
        }
        finally { $connection.Dispose() }
    }
    if (-not $ready) { throw 'The disposable SQL Server did not become ready within three minutes.' }
    Write-Output 'PASS: disposable loopback SQL Server is ready'

    $arguments = @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
        (Join-Path $PSScriptRoot 'Invoke-WebHostedWcfProbe.ps1'), '-Product', 'WebSurvey', '-HttpsPort', $HttpsPort)
    if ($SurveyApiDirectory) { $arguments += @('-SurveyApiDirectory', $SurveyApiDirectory) }
    & (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe') @arguments
    if ($LASTEXITCODE -ne 0) { throw "Container-backed hosted probe failed ($LASTEXITCODE)." }
}
finally {
    [Environment]::SetEnvironmentVariable('MSSQL_SA_PASSWORD', $previousPassword, 'Process')
    [Environment]::SetEnvironmentVariable('EPI_SYNTHETIC_SQL_CONNECTION', $previousConnection, 'Process')
    if ($containerId) {
        [void](& $docker.Source rm --force $containerId)
        if ($LASTEXITCODE -ne 0) { throw 'Could not remove the disposable SQL Server container.' }
        Write-Output 'Removed disposable SQL Server container.'
    }
}
