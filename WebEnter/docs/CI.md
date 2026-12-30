# Web Enter CI

The [synthetic web workflow](../../.github/workflows/web-enter-synthetic.yml)
runs on changes to Web Enter and manual dispatch. The
[exhaustive regression workflow](../../.github/workflows/web-enter-exhaustive.yml)
runs nightly and by manual dispatch. Workflow definitions live at the combined
repository root; the Web Enter-specific build, test, packaging, browser, and
hosted-probe tooling remains under `WebEnter/`.

CheckCodeEngine C# implementation sources shared with Web Survey live under
[`Shared\Epi.Web.CheckCodeEngine`](../../Shared/Epi.Web.CheckCodeEngine). The
Web Enter project compiles those sources into its own assembly through the
shared legacy-MSBuild props file. The six divergent rules, assembly metadata,
project file, `app.config`, grammar resources, vendor DLLs, and JavaScript
runtimes remain product-local.

The exhaustive workflow executes baseline/current differential
comparisons in three shards (edge, mobile, desktop engines) using
`eng\Invoke-WebEnterExhaustiveSuite.ps1 -Target Both`. The suite is pinned to
the accepted product state at `9fc7a9d`; package comparison uses `fab697e`.
Both original commits are mapped to history-rewritten commits in
[`eng\regression-baselines.json`](../../eng/regression-baselines.json); full
commit maps and credential-redaction provenance are documented in
[`eng\README-history-import.md`](../../eng/README-history-import.md). Change
these baselines only when intentionally accepting a new regression state.
Synthetic fixture IDs that affect
visible values or ordering are fixed across the isolated baseline/current runs;
server-generated organization keys are masked in the organization-list
screenshots with a color matched to the row background. Each shard publishes
sanitized reports, recordings, screenshots, response snapshots, server-error
captures, and commit metadata. Comparisons for a test are skipped unless that
test passed in both runs; the aggregate database snapshot is skipped when
either run has failed tests because its changes cannot be attributed to a
passing test. These skips are listed in `differential-report.json`. The workflow
keeps read-only repository permissions.

## Runner requirements

The hosted job uses `windows-2022` with Visual Studio Build Tools and its web
and SQL database workloads, IIS Express, SQL Server LocalDB, Microsoft Edge,
Node.js 22.23.5, and npm 10.9.9. It exports Web Enter's mapped Database schema
pin and checks out the pinned Survey API fixture. Keep those revisions in sync
with compatible product changes. The hosted Report fixture requires the
`SurveyReportsInfo` and `SurveyReports` tables in the pinned database model;
local validation defaults to the current `Database/` project unless an explicit
schema snapshot directory is supplied.

## Validation performed

`eng\Invoke-WebEnterCiValidation.ps1` is guarded to run only in GitHub Actions
on a hosted Windows runner. It restores the private legacy framework reference
assemblies, rebuilds Survey API, the mapped Database schema, and Web Enter in Release, runs
the 168-test Web Enter unit baseline, and checks the published package and
precompiled Razor views. It then runs offline Edge smokes against the published
Report, desktop, and mobile layouts, followed by synthetic WCF/MVC validation
using an isolated LocalDB database and temporary HTTPS certificate.
LocalDB creation and startup share three attempts. A native error on stderr
counts as a failure even if SqlLocalDB exits with code zero. The probe logs
the error and the tail of the isolated instance's SQL Server engine log (if
present) before removing any incomplete instance and its leftover files so each
retry starts clean. Pre-existing instances and files are never reused or
removed. Cleanup failures stop the probe before schema deployment.
The configuration guard checks both MVC and external WCF host settings.
Hosted Playwright runs the same sign-in, forms list, desktop save/reload,
unsaved-change and email-validation dialogs, related-record navigation,
mobile survey, and Report checks in both external (`/mvc`) and integrated
(`/integrated`) service modes. A failed WCF forms lookup must return a typed
fault rather than a successful empty list.

The Web Enter-only hosted probe keeps provisioning and cleanup in
`eng\Invoke-WebHostedWcfProbe.ps1`. It dot-sources fixtures, MVC checks and
sign-in/browser stages from `eng\hosted\`. The exhaustive runner uses
`-EnvironmentOnly`, `-SkipBrowserProbe` and `-SuiteScript` to host its
baseline and current suites without running the synthetic assertions first.

The workflow also restores and tests the Report frontend assets. It uses
read-only repository permissions and uploads no generated configuration,
credentials, databases, hosted packages, or logs. The synthetic checks do not
validate production credentials, live identity providers, SMTP, deployment,
or production hosting.

## Local checks

From a Windows PowerShell session with Visual Studio Build Tools, LocalDB,
SqlPackage, IIS Express, Edge, and Node.js available:

```powershell
.\eng\Initialize-Build.ps1
.\eng\Invoke-Build.ps1 -Repository @('SurveyApi','Database','WebEnter') -Configuration Release -Rebuild
.\eng\Invoke-WebEnterTestBaseline.ps1
$site = .\eng\Test-WebEnterViewPackage.ps1 -IncludeWcf
.\eng\tests\Test-WebEnterConfigTemplate.ps1
.\eng\tests\Test-IsolatedLocalDb.ps1
Push-Location .\eng\browser-tests
npm ci --ignore-scripts
Pop-Location
node .\eng\browser-tests\web-enter-report-smoke.js $site
node .\eng\browser-tests\web-enter-desktop-smoke.js $site
node .\eng\browser-tests\web-enter-mobile-smoke.js $site
```

The full hosted validation wrapper intentionally refuses to run outside a
GitHub-hosted Windows runner. Locally, with an existing IIS Express development
certificate bound to an unused HTTPS port (44300 by default), run the same
product probe without creating or replacing machine-wide certificate bindings:

```powershell
$wcf = Join-Path (Split-Path $site -Parent) 'Epi.Web.WCF.SurveyHost'
.\eng\Invoke-WebHostedWcfProbe.ps1 -Product WebEnter -HttpsPort 44300 `
    -PublishedMvcDirectory $site -PublishedWcfDirectory $wcf
```

The Workspace build guide documents the separate validation lanes for Survey
API and Web Survey.

## Exhaustive differential suite

The exhaustive suite lives in `eng\browser-tests\exhaustive` and captures:

- per-test recordings (`recordings\**\*.json`)
- accessibility checkpoint summaries (`axe:*` checkpoints)
- full-page screenshots (`screens\**\*.png`)
- stored response XML snapshots (`db-snapshot.json`)
- server-side exception mail captures (`server-errors\**\*.txt`)

When `-Target Both` is used, `eng\Invoke-WebEnterExhaustiveSuite.ps1` runs
`compare-differential.js`, which fails on:

- recording checkpoint changes (excluding `axe:*`, `problems`, and
  `knownPreexistingProblems`)
- new/increased axe violations versus baseline
- new browser/server problems versus baseline
- screenshot pixel deltas
- database snapshot differences

The comparator tests run before the hosted suite. Screenshot metadata ties
each image to its Playwright test so failed or incomplete tests are not treated
as visual regressions. Expected problems are recorded separately from known
pre-existing problems; explicitly allowed errors do not produce server-error
captures.

Expected differences and verified rendering noise must be listed in
`eng\browser-tests\exhaustive\expected-differences.json`. Only the Firefox
filled page-three screenshot allows up to 0.0081% differing pixels (146 at
the recorded size) for the observed Exit button border variation.

Local run:

```powershell
Push-Location .\eng\browser-tests
npm ci --ignore-scripts
Pop-Location
.\eng\Invoke-WebEnterExhaustiveSuite.ps1 -Target Both -ResultsDirectory artifacts\tests\exhaustive\local
```

Published package baseline/current crawl:

```powershell
.\eng\Compare-WebEnterPublishedPackage.ps1 -BaselineRef fab697e -CurrentOutDirectory <out-dir>
```
