[CmdletBinding()]
param(
    # Last commit before any view, script, style, package, or framework change; it already carries the
    # configuration template, key material, HTTPS data-service, and SAMS callback changes the hosted harness needs.
    [string]$Ref = 'fab697e',
    [string]$ArtifactsDirectory
)

$ErrorActionPreference = 'Stop'
$eng = $PSScriptRoot
$webEnter = Split-Path $eng -Parent
$repositoryRoot = (& git -C $webEnter rev-parse --show-toplevel).Trim()
if ($LASTEXITCODE -ne 0 -or -not $repositoryRoot) { throw "Could not locate the combined repository from $webEnter." }
if ([string]::IsNullOrWhiteSpace($ArtifactsDirectory)) { $ArtifactsDirectory = Join-Path $webEnter 'artifacts' }
$nuget = Join-Path $webEnter 'scratch\nuget.exe'
if (-not (Test-Path -LiteralPath $nuget)) { throw "NuGet CLI is missing: $nuget. Run eng\Initialize-Build.ps1 first." }
$msbuild = (& (Join-Path $eng 'Get-WebTestPlatform.ps1')).MSBuild

# Windows PowerShell turns native stderr (git progress, NuGet warnings) into terminating errors under 'Stop'.
function Invoke-Native([string]$Log, [scriptblock]$Command) {
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $Command *> $Log
        return $LASTEXITCODE
    }
    finally { $ErrorActionPreference = $previous }
}

$baselineMapPath = Join-Path $repositoryRoot 'eng\regression-baselines.json'
if (-not (Test-Path -LiteralPath $baselineMapPath)) { throw "Regression baseline map is missing: $baselineMapPath" }
$baselineMap = Get-Content -LiteralPath $baselineMapPath -Raw | ConvertFrom-Json
$mappedPins = @($baselineMap.WebEnter.PSObject.Properties.Value |
    Where-Object { $_.originalCommit.StartsWith($Ref, [StringComparison]::OrdinalIgnoreCase) })
if ($mappedPins.Count -gt 1) { throw "Baseline ref '$Ref' is ambiguous in $baselineMapPath." }
$resolvedRef = if ($mappedPins.Count -eq 1) { $mappedPins[0].importedCommit } else { $Ref }
$expectedProductTree = if ($mappedPins.Count -eq 1) { $mappedPins[0].importedProductTree } else { $null }

$commit = (& git -C $repositoryRoot rev-parse --verify "$resolvedRef^{commit}").Trim()
if ($LASTEXITCODE -ne 0 -or -not $commit) { throw "Baseline ref does not resolve to a commit: $Ref" }
$productTree = (& git -C $repositoryRoot rev-parse --verify ('{0}:WebEnter' -f $commit)).Trim()
if ($LASTEXITCODE -ne 0 -or -not $productTree) { throw "Baseline commit does not contain WebEnter/: $Ref" }
if ($expectedProductTree -and $productTree -ne $expectedProductTree) {
    throw "Mapped baseline tree mismatch for '$Ref': expected $expectedProductTree, found $productTree."
}
$short = $commit.Substring(0, 12)
$root = Join-Path $ArtifactsDirectory "baseline\$short"
# The worktree must sit outside this repository so NuGet and MSBuild do not inherit its NuGet.Config and
# Directory.Packages.props.
$source = Join-Path (Split-Path $repositoryRoot -Parent) "Epi-Info-Web.worktrees\baseline-$short"
$sourceProduct = Join-Path $source 'WebEnter'
$out = Join-Path $root 'out'
New-Item -ItemType Directory -Path $root -Force | Out-Null
New-Item -ItemType Directory -Path (Split-Path $source -Parent) -Force | Out-Null

if (Test-Path -LiteralPath $source) {
    $existing = (& git -C $source rev-parse HEAD).Trim()
    if ($existing -ne $commit) { throw "Existing baseline worktree $source is at $existing, not $commit. Remove it first." }
} else {
    $exit = Invoke-Native (Join-Path $root 'worktree.log') { git -C $repositoryRoot worktree add --detach $source $commit }
    if ($exit -ne 0) { throw "Could not create the baseline worktree. See $root\worktree.log" }
}

$solution = Join-Path $sourceProduct 'Epi Info Web Enter.sln'
$exit = Invoke-Native (Join-Path $root 'restore.log') {
    & $nuget restore $solution -NonInteractive -MSBuildPath (Split-Path $msbuild -Parent) `
        -PackagesDirectory (Join-Path $sourceProduct 'packages') `
        -Source 'https://api.nuget.org/v3/index.json' -Verbosity quiet
}
if ($exit -ne 0) { throw "Baseline package restore failed. See $root\restore.log" }

$projects = @(
    @{ Name = 'mvc'; Path = Join-Path $sourceProduct 'Epi.Web\Epi.Web.csproj' },
    @{ Name = 'wcf'; Path = Join-Path $sourceProduct 'Epi.Web.WCF.PublishServer\Epi.Web.WCF.SurveyHost.csproj' }
)
foreach ($project in $projects) {
    $log = Join-Path $root "$($project.Name)-build.log"
    $exit = Invoke-Native $log {
        & $msbuild $project.Path /nologo /nr:false /m:2 /t:Rebuild `
            /p:Configuration=Release /p:Platform=AnyCPU "/p:OutDir=$out\" `
            /p:Disable_CopyWebApplication=false /p:RestorePackages=false `
            "/p:CustomAfterMicrosoftCommonTargets=$eng\LegacyFrameworkReferences.targets" `
            "/p:CustomBeforeMicrosoftCommonTargets=$eng\IsolatedIntermediates.targets" `
            "/p:IsolatedIntermediateRoot=$root\obj-$($project.Name)" /v:minimal
    }
    if ($exit -ne 0) { throw "Baseline $($project.Name) build failed. See $log" }
}

$mvc = Join-Path $out '_PublishedWebsites\Epi.Web'
$wcf = Join-Path $out '_PublishedWebsites\Epi.Web.WCF.SurveyHost'
foreach ($path in @((Join-Path $mvc 'bin\Epi.Web.MVC.dll'), (Join-Path $wcf 'bin\Epi.Web.WCF.SurveyHost.dll'))) {
    if (-not (Test-Path -LiteralPath $path)) { throw "Baseline publish is missing $path" }
}
[pscustomobject]@{ Ref = $resolvedRef; OriginalRef = $Ref; Commit = $commit; Source = $source; SourceProduct = $sourceProduct; ProductTree = $productTree; PublishedMvcDirectory = $mvc; PublishedWcfDirectory = $wcf }
