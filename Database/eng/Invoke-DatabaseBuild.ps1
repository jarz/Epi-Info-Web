[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$artifacts = Join-Path $root 'artifacts'
$scratch = Join-Path $artifacts 'scratch'
$frameworkPackages = Join-Path $scratch 'framework-packages'
$buildOutput = Join-Path $artifacts 'build'
$binaryOutput = Join-Path $artifacts 'bin\Database\Release'
$bootstrap = Join-Path $PSScriptRoot 'framework-reference-bootstrap\Bootstrap.csproj'
$solution = Join-Path $root 'EpiInfo.Database.EIWeb\EpiInfo.Database.EIWeb.sln'
$frameworkTargets = Join-Path $PSScriptRoot 'LegacyFrameworkReferences.targets'
$nuget = Join-Path $scratch 'nuget.exe'
$nugetVersion = '6.14.0'
$frameworkReferenceVersion = '1.0.3'
$referenceTarget = Join-Path $frameworkPackages "microsoft.netframework.referenceassemblies.net452\$frameworkReferenceVersion\build\Microsoft.NETFramework.ReferenceAssemblies.net452.targets"
$restoreLog = Join-Path $buildOutput 'Database-restore.log'
$buildLog = Join-Path $buildOutput 'Database-build.log'
$consoleLog = Join-Path $buildOutput 'Database-console.log'
$resultPath = Join-Path $buildOutput 'Database-result.json'

foreach ($directory in @($scratch, $buildOutput, $binaryOutput)) {
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
}

$msbuildCommand = Get-Command MSBuild.exe -ErrorAction SilentlyContinue
if ($msbuildCommand) {
    $msbuild = $msbuildCommand.Source
} else {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path -LiteralPath $vswhere)) { throw 'Visual Studio Installer was not found.' }
    $msbuild = & $vswhere -latest -products '*' -requires Microsoft.Component.MSBuild -find 'MSBuild\Current\Bin\MSBuild.exe'
    if ($LASTEXITCODE -ne 0 -or -not $msbuild) { throw 'Visual Studio MSBuild was not found.' }
}
if (-not (Test-Path -LiteralPath $msbuild -PathType Leaf)) { throw "MSBuild was not found: $msbuild" }
foreach ($path in @($bootstrap, $solution, $frameworkTargets)) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Required build input not found: $path" }
}

if (-not (Test-Path -LiteralPath $nuget -PathType Leaf)) {
    Invoke-WebRequest 'https://dist.nuget.org/win-x86-commandline/v6.14.0/nuget.exe' -OutFile $nuget
}
$signature = Get-AuthenticodeSignature -FilePath $nuget
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'Microsoft Corporation') {
    throw 'NuGet CLI must have a valid Microsoft Authenticode signature.'
}
$installedNuGetVersion = (Get-Item -LiteralPath $nuget).VersionInfo.ProductVersion
if ($installedNuGetVersion -notlike "$nugetVersion*") { throw "Expected NuGet $nugetVersion; found $installedNuGetVersion." }

Write-Output '=== Restoring locked .NET Framework 4.5.2 reference assemblies ==='
$previousPackages = [Environment]::GetEnvironmentVariable('NUGET_PACKAGES', 'Process')
try {
    $env:NUGET_PACKAGES = $frameworkPackages
    & $nuget restore $bootstrap -Source 'https://api.nuget.org/v3/index.json' -NonInteractive -LockedMode -MSBuildPath (Split-Path $msbuild -Parent) -Verbosity quiet *> $restoreLog
    $restoreExit = $LASTEXITCODE
}
finally {
    if ($null -eq $previousPackages) {
        Remove-Item Env:\NUGET_PACKAGES -ErrorAction SilentlyContinue
    } else {
        [Environment]::SetEnvironmentVariable('NUGET_PACKAGES', $previousPackages, 'Process')
    }
}
if ($restoreExit -ne 0) {
    Get-Content -LiteralPath $restoreLog | Write-Output
    throw "Locked framework reference restore failed ($restoreExit). See $restoreLog."
}
if (-not (Test-Path -LiteralPath $referenceTarget -PathType Leaf)) {
    throw "The .NET Framework 4.5.2 reference target was not restored: $referenceTarget"
}

Write-Output '=== Rebuilding the SQL Server 2012 database model ==='
$arguments = @(
    $solution,
    '/nologo',
    '/m:2',
    '/nr:false',
    '/t:Rebuild',
    '/p:Configuration=Release',
    "/p:OutDir=$binaryOutput\",
    '/p:RestorePackages=false',
    "/p:CustomAfterMicrosoftCommonTargets=$frameworkTargets",
    "/flp:logfile=$buildLog;verbosity=normal"
)
& $msbuild @arguments 2>&1 | Tee-Object -FilePath $consoleLog
$buildExit = $LASTEXITCODE
if ($buildExit -ne 0) { throw "Database build failed ($buildExit). See $buildLog and $consoleLog." }

$dacpac = Join-Path $binaryOutput 'EpiInfo.Database.EIWeb.dacpac'
if (-not (Test-Path -LiteralPath $dacpac -PathType Leaf)) { throw "Database build did not produce the expected DACPAC: $dacpac" }
$dacpacInfo = Get-Item -LiteralPath $dacpac
if ($dacpacInfo.Length -le 0) { throw "Database build produced an empty DACPAC: $dacpac" }

[pscustomobject]@{
    Repository = 'Database-Web'
    Configuration = 'Release'
    ValidationScope = 'SqlProjectCompilationOnly'
    BuildExitCode = $buildExit
    Status = 'Passed'
    DACPAC = $dacpac
    DACPACLength = $dacpacInfo.Length
    BuildLog = $buildLog
    FinishedAt = (Get-Date).ToString('o')
} | ConvertTo-Json | Set-Content -LiteralPath $resultPath

Write-Output "PASS: SQL schema compiled to $dacpac ($($dacpacInfo.Length) bytes)."
