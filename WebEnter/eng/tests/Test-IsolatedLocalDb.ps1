$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop') { throw 'Run this test with Windows PowerShell.' }

$initializer = Join-Path (Split-Path $PSScriptRoot -Parent) 'Initialize-IsolatedLocalDb.ps1'
$instance = 'EpiSurveyApiTest_0123456789ab'
$instanceDirectory = Join-Path $env:LOCALAPPDATA "Microsoft\Microsoft SQL Server Local DB\Instances\$instance"
$state = @{}

function SqlLocalDB.exe {
    param([string]$action, [string]$name)
    switch ($action) {
        'info' {
            $state.InfoCalls++
            if ($state.FailInfoAt -eq $state.InfoCalls) {
                & $env:ComSpec /c 'echo enumeration failed 1>&2 & exit /b 23'
            }
            else {
                $global:LASTEXITCODE = 0
                if ($state.Present) { $instance }
            }
        }
        'create' {
            if ($name -cne $instance) { throw "Unexpected instance: $name" }
            if ($state.FilesPresent) { throw 'Cannot create the instance over files left by an earlier attempt.' }
            $state.CreateCalls++
            if ($state.CreateCalls -le $state.FailCreates) {
                $state.Present = $state.CreatePartial
                $state.FilesPresent = $state.CreatePartial
                & $env:ComSpec /c "echo first native error 1>&2 & echo second native error 1>&2 & exit /b $($state.CreateFailureExitCode)"
            }
            else {
                $state.Present = $true
                $global:LASTEXITCODE = 0
                'created'
            }
        }
        'start' {
            if ($name -cne $instance -or -not $state.Present) { throw "Cannot start instance: $name" }
            $state.StartCalls++
            if ($state.StartCalls -le $state.FailStarts) {
                $state.FilesPresent = $true
                & $env:ComSpec /c 'echo SQL Server process failed to start 1>&2 & exit /b 0'
            }
            else {
                $global:LASTEXITCODE = 0
                'started'
            }
        }
        'delete' {
            if ($name -cne $instance) { throw "Unexpected instance: $name" }
            $state.DeleteCalls++
            if ($state.FailDelete) {
                & $env:ComSpec /c 'echo deletion failed 1>&2 & exit /b 0'
            }
            else {
                $state.Present = $false
                $global:LASTEXITCODE = 0
                'deleted'
            }
        }
        default { throw "Unexpected LocalDB operation: $action" }
    }
}

function Start-Sleep {
    param([int]$Seconds)
    $state.Sleeps += $Seconds
}

function Test-Path {
    param([string]$LiteralPath, [string]$PathType)
    if ($LiteralPath -ceq $instanceDirectory) { return $state.FilesPresent }
    if ($LiteralPath -cne (Join-Path $instanceDirectory 'error.log')) { throw "Unexpected path: $LiteralPath" }
    return $state.EngineLogAvailable
}

function Remove-Item {
    param([string]$LiteralPath, [switch]$Recurse, [switch]$Force)
    if ($LiteralPath -cne $instanceDirectory -or $state.Present -or -not $Recurse -or -not $Force) {
        throw 'Cleanup must remove only the owned instance directory after unregistering it.'
    }
    $state.FilesPresent = $false
}

function Get-Content {
    param([string]$LiteralPath, [int]$Tail)
    $expected = Join-Path $env:LOCALAPPDATA "Microsoft\Microsoft SQL Server Local DB\Instances\$instance\error.log"
    if ($LiteralPath -cne $expected -or $Tail -ne 30 -or -not $state.Present) {
        throw 'Expected a bounded read of the owned instance log before cleanup.'
    }
    'SQL engine startup diagnostic'
}

function Reset-Scenario {
    $state.Present = $false
    $state.FilesPresent = $false
    $state.FailCreates = 0
    $state.CreateFailureExitCode = 42
    $state.FailStarts = 0
    $state.FailInfoAt = 0
    $state.FailDelete = $false
    $state.CreatePartial = $true
    $state.EngineLogAvailable = $false
    $state.InfoCalls = 0
    $state.CreateCalls = 0
    $state.StartCalls = 0
    $state.DeleteCalls = 0
    $state.Sleeps = @()
}

function Invoke-Scenario {
    $messages = New-Object 'System.Collections.Generic.List[string]'
    $failure = $null
    try { & $initializer -Instance $instance | ForEach-Object { $messages.Add([string]$_) } }
    catch { $failure = $_.Exception.Message }
    [pscustomobject]@{ Messages = ($messages -join "`n"); Failure = $failure }
}

Reset-Scenario
$state.FailCreates = 1
$state.CreateFailureExitCode = 0
$result = Invoke-Scenario
if ($result.Failure -or $state.CreateCalls -ne 2 -or $state.DeleteCalls -ne 1 -or
    $state.StartCalls -ne 1 -or -not $state.Present -or ($state.Sleeps -join ',') -ne '1' -or
    $result.Messages -notmatch 'first native error' -or $result.Messages -notmatch 'second native error') {
    throw "Zero-exit create failure was not logged, cleaned up and retried: $($result | Out-String)"
}

Reset-Scenario
$state.FailStarts = 1
$state.EngineLogAvailable = $true
$result = Invoke-Scenario
if ($result.Failure -or $state.CreateCalls -ne 2 -or $state.StartCalls -ne 2 -or $state.DeleteCalls -ne 1 -or
    -not $state.Present -or ($state.Sleeps -join ',') -ne '1' -or $result.Messages -notmatch 'SQL Server process failed to start' -or
    $result.Messages -notmatch 'SQL engine startup diagnostic') {
    throw "Zero-exit startup failure was not logged, cleaned up and retried: $($result | Out-String)"
}

Reset-Scenario
$state.FailCreates = 1
$state.CreatePartial = $false
$result = Invoke-Scenario
if ($result.Failure -or $state.CreateCalls -ne 2 -or $state.DeleteCalls -ne 0 -or -not $state.Present -or
    $result.Messages -notmatch 'did not write an engine log for attempt 1') {
    throw "Failure without a partial instance was not retried safely: $($result | Out-String)"
}

Reset-Scenario
$state.FailCreates = 3
$result = Invoke-Scenario
if ($result.Failure -notmatch 'after 3 attempts \(42\)' -or $state.CreateCalls -ne 3 -or
    $state.DeleteCalls -ne 3 -or $state.Present -or $state.FilesPresent -or ($state.Sleeps -join ',') -ne '1,2' -or
    $result.Messages -notmatch 'first native error' -or $result.Messages -notmatch 'second native error') {
    throw "Persistent failure did not preserve diagnostics and clean up: $($result | Out-String)"
}

Reset-Scenario
$state.Present = $true
$result = Invoke-Scenario
if ($result.Failure -notmatch 'Refusing to reuse' -or $state.CreateCalls -ne 0 -or $state.DeleteCalls -ne 0) {
    throw "Existing instance was not protected: $($result | Out-String)"
}

Reset-Scenario
$state.FilesPresent = $true
$result = Invoke-Scenario
if ($result.Failure -notmatch 'Refusing to reuse' -or $state.CreateCalls -ne 0 -or -not $state.FilesPresent) {
    throw "Pre-existing instance files were not protected: $($result | Out-String)"
}

Reset-Scenario
$state.FailInfoAt = 1
$result = Invoke-Scenario
if ($result.Failure -notmatch 'Could not enumerate LocalDB instances \(23\)' -or
    $result.Messages -notmatch 'enumeration failed' -or $state.CreateCalls -ne 0) {
    throw "Enumeration failure was not surfaced: $($result | Out-String)"
}

Reset-Scenario
$state.FailCreates = 1
$state.FailInfoAt = 2
$result = Invoke-Scenario
if ($result.Failure -notmatch 'Could not check for an incomplete LocalDB instance .* \(23\)' -or
    $result.Messages -notmatch 'enumeration failed' -or $state.CreateCalls -ne 1 -or $state.DeleteCalls -ne 0) {
    throw "Failed cleanup enumeration was not surfaced: $($result | Out-String)"
}

Reset-Scenario
$state.FailCreates = 1
$state.FailDelete = $true
$result = Invoke-Scenario
if ($result.Failure -notmatch 'Could not remove the incomplete LocalDB instance .* \(reported an error on stderr despite exit code 0\)' -or
    $result.Messages -notmatch 'deletion failed' -or $state.CreateCalls -ne 1) {
    throw "Cleanup failure was not surfaced: $($result | Out-String)"
}

Write-Output 'PASS: LocalDB retry, diagnostics, ownership and cleanup checks'
