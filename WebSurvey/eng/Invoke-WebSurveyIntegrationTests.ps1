[CmdletBinding()]
param(
    [string]$Root,
    [string]$NuGet,
    [string]$OutputDirectory,
    [string]$BinaryDirectory,
    [string]$ExpectedTests,
    [string]$VisualStudioInstallation,
    # Builds incrementally instead of rebuilding; intended for local iteration.
    [switch]$Incremental,
    # Reuses an existing build in BinaryDirectory.
    [switch]$NoBuild,
    # Runs a VSTest filter and skips the exact-identity gate; intended for local iteration only.
    [string]$TestCaseFilter
)

# Runs the hosted Web Survey integration tests (Epi.Web.IntegrationTests). The tests need the hosted stack that
# Invoke-WebHostedWcfProbe.ps1 provisions and describes through EPI_HOSTED_* environment variables; without it
# every test is Inconclusive and the gate fails.
$ErrorActionPreference = 'Stop'
$workspace = Split-Path -Path $PSScriptRoot -Parent
if ([string]::IsNullOrWhiteSpace($Root)) { $Root = Split-Path -Path $workspace -Parent }
if ([string]::IsNullOrWhiteSpace($NuGet)) { $NuGet = Join-Path $workspace 'scratch\nuget.exe' }
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) { $OutputDirectory = Join-Path $workspace 'artifacts\tests\WebSurveyIntegration' }
if ([string]::IsNullOrWhiteSpace($BinaryDirectory)) { $BinaryDirectory = Join-Path $workspace 'artifacts\bin\WebSurveyIntegration\Release' }
if ([string]::IsNullOrWhiteSpace($ExpectedTests)) { $ExpectedTests = Join-Path $PSScriptRoot 'WebSurveyIntegrationBaseline.json' }

$platformArguments = @{}
if ($PSBoundParameters.ContainsKey('VisualStudioInstallation')) {
    $platformArguments.InstallationPath = $VisualStudioInstallation
}
$testPlatform = & (Join-Path $PSScriptRoot 'Get-WebTestPlatform.ps1') @platformArguments
$msbuild = $testPlatform.MSBuild
$testRunner = $testPlatform.VSTest
if (-not (Test-Path $msbuild)) { throw "Visual Studio MSBuild was not found: $msbuild" }
if (-not (Test-Path $testRunner)) { throw "VSTest console was not found: $testRunner" }
if (-not (Test-Path $NuGet)) { throw "NuGet CLI is missing: $NuGet. Run eng\Initialize-Build.ps1 first." }

$webSurveyDirectory = Join-Path $Root 'WebSurvey'
$solution = Join-Path $webSurveyDirectory 'Epi Info Web Survey.sln'
$project = Join-Path $webSurveyDirectory 'Epi.Web.IntegrationTests\Epi.Web.IntegrationTests.csproj'
$binaryDirectory = $BinaryDirectory.TrimEnd('\', '/') + '\'
$timestamp = Get-Date -Format 'yyyyMMdd-HHmmssfff'
foreach ($path in @($solution, $project)) {
    if (-not (Test-Path -LiteralPath $path)) { throw "Required integration test input does not exist: $path" }
}
if (-not $TestCaseFilter -and -not (Test-Path -LiteralPath $ExpectedTests)) {
    throw "Required integration test baseline does not exist: $ExpectedTests"
}
$packageLayout = & (Join-Path $PSScriptRoot 'Get-WebTestPackageLayout.ps1') -Project $project `
    -PackageDirectory (Join-Path $webSurveyDirectory 'packages') -BinaryDirectory $binaryDirectory
if (-not $packageLayout.PackageReference) { throw 'The integration test project must use PackageReference with a lock file.' }
$adapterPath = $packageLayout.AdapterPath

New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
$OutputDirectory = (Resolve-Path -LiteralPath $OutputDirectory).ProviderPath
$solutionRestoreLog = Join-Path $OutputDirectory "integration-solution-restore-$timestamp.log"
$testRestoreLog = Join-Path $OutputDirectory "integration-tests-restore-$timestamp.log"
$buildLog = Join-Path $OutputDirectory "integration-tests-build-$timestamp.log"
$buildConsoleLog = Join-Path $OutputDirectory "integration-tests-build-console-$timestamp.log"
$testLog = Join-Path $OutputDirectory "integration-tests-vstest-$timestamp.log"
$trx = Join-Path $OutputDirectory "integration-tests-$timestamp.trx"

if (-not $NoBuild) {
    Write-Output '=== Restoring Web Survey integration test packages ==='
    $msbuildDirectory = Split-Path $msbuild -Parent
    & $NuGet restore $solution -NonInteractive -MSBuildPath $msbuildDirectory -Source 'https://api.nuget.org/v3/index.json' -Verbosity quiet *> $solutionRestoreLog
    if ($LASTEXITCODE -ne 0) { throw "Web Survey solution package restore failed. See $solutionRestoreLog" }
    & $NuGet restore $project -NonInteractive -MSBuildPath $msbuildDirectory -SolutionDirectory (Resolve-Path -LiteralPath $webSurveyDirectory).ProviderPath -Source 'https://api.nuget.org/v3/index.json' -Verbosity quiet *> $testRestoreLog
    if ($LASTEXITCODE -ne 0) { throw "Integration test package restore failed. See $testRestoreLog" }

    Write-Output '=== Building Epi.Web.IntegrationTests (Release, AnyCPU) ==='
    New-Item -ItemType Directory -Path $binaryDirectory -Force | Out-Null
    $frameworkTargets = Join-Path $PSScriptRoot 'LegacyFrameworkReferences.targets'
    $target = if ($Incremental) { 'Build' } else { 'Rebuild' }
    & $msbuild $project /nologo /m:2 /nr:false "/t:$target" /p:Configuration=Release /p:Platform=AnyCPU "/p:OutDir=$binaryDirectory" /p:RestorePackages=false /p:Disable_CopyWebApplication=true "/p:CustomAfterMicrosoftCommonTargets=$frameworkTargets" /v:minimal "/flp:logfile=$buildLog;verbosity=normal" *> $buildConsoleLog
    if ($LASTEXITCODE -ne 0) { throw "Integration test build failed. See $buildLog and $buildConsoleLog" }
}
$assembly = Join-Path $binaryDirectory 'Epi.Web.IntegrationTests.dll'
if (-not (Test-Path -LiteralPath $assembly)) { throw "Integration test assembly was not produced: $assembly" }
if (-not (Test-Path -LiteralPath (Join-Path $adapterPath 'NUnit3.TestAdapter.dll') -PathType Leaf)) { throw "NUnit adapter not found: $adapterPath" }

Write-Output '=== Running Web Survey hosted integration tests ==='
$vstestArguments = @($assembly, "/TestAdapterPath:$adapterPath", "/Logger:trx;LogFileName=$trx")
if ($TestCaseFilter) { $vstestArguments += "/TestCaseFilter:$TestCaseFilter" }
$previousErrorActionPreference = $ErrorActionPreference
try {
    $ErrorActionPreference = 'Continue'
    & $testRunner @vstestArguments *> $testLog
    $testExitCode = $LASTEXITCODE
}
finally { $ErrorActionPreference = $previousErrorActionPreference }
if (-not (Test-Path -LiteralPath $trx)) { throw "VSTest did not write the TRX result. See $testLog" }

[xml]$document = Get-Content -LiteralPath $trx -Raw -Encoding UTF8
$outcomes = @($document.SelectNodes("//*[local-name()='UnitTestResult']") | ForEach-Object {
    [pscustomobject]@{ Name = $_.GetAttribute('testName'); Outcome = $_.GetAttribute('outcome'); Message = $_.SelectSingleNode(".//*[local-name()='Message']").InnerText }
})
foreach ($outcome in $outcomes) {
    if ($outcome.Outcome -eq 'Passed') { Write-Output "PASS: $($outcome.Name)" }
    else {
        $firstLine = if ($outcome.Message) { ($outcome.Message -split "`r?`n")[0] } else { '' }
        Write-Output "$($outcome.Outcome.ToUpperInvariant()): $($outcome.Name) $firstLine"
    }
}
if ($TestCaseFilter) {
    Write-Output "Filtered run ($TestCaseFilter): $(@($outcomes | Where-Object Outcome -eq 'Passed').Count) of $($outcomes.Count) passed; baseline gate skipped."
    if ($testExitCode -ne 0 -or @($outcomes | Where-Object Outcome -ne 'Passed').Count -gt 0) {
        throw "Filtered integration tests failed. See $testLog and $trx"
    }
    return
}
if ($testExitCode -ne 0) { throw "Integration tests failed (VSTest exit code $testExitCode). See $testLog and $trx" }
$verified = & (Join-Path $PSScriptRoot 'Test-WebSurveyTestResults.ps1') -Trx $trx -ExitCode $testExitCode -ExpectedTests $ExpectedTests
Write-Output "PASS: $($verified.Passed) of $($verified.Total) hosted integration tests passed and match the approved baseline"
