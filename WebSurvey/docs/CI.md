# Web Survey CI

The [synthetic web workflow](../../.github/workflows/web-survey-synthetic.yml)
runs on changes to Web Survey and manual dispatch. The
[offline browser matrix](../../.github/workflows/web-survey-offline-ui.yml)
remains scheduled and manually dispatched. These workflow definitions live at
the combined repository root; the product build, test, browser, and hosted
probe tooling remains under `WebSurvey/`.

## Runner requirements

The hosted job uses `windows-2022` with Visual Studio Build Tools and its web
and SQL database workloads, IIS Express, SQL Server LocalDB, Microsoft Edge,
Node.js 22.23.5, and npm 10.9.9. It exports Web Survey's mapped Database
schema pin and checks out the pinned Survey API fixture as inputs. Keep those
schema and fixture revisions in sync with compatible product changes.

## Validation performed

`eng\Invoke-WebSurveyCiValidation.ps1` is guarded to run only in GitHub Actions
on a hosted Windows runner. It restores the private legacy framework reference
assemblies, rebuilds Survey API, the mapped Database schema, and Web Survey in Release, runs
the 195-test Web Survey unit baseline, and executes offline Edge desktop and
mobile respondent-layout smokes, Survey Manager form/widget smoke, keyboard
focus and dialog-dismissal checks, and C3/D3 rendering smoke. It then runs
synthetic WCF/MVC validation for external and integrated service modes using
an isolated LocalDB database and temporary HTTPS certificate. Hosted browser
probes cover survey response entry and manager report/export behavior.

The hosted probe provisions the stack (database, IIS Express sites, certificate,
configuration) and then runs the
[Epi.Web.IntegrationTests](../Epi.Web.IntegrationTests) NUnit project against it
through `eng\Invoke-WebSurveyIntegrationTests.ps1`. The project reads the live
endpoints and databases from `EPI_HOSTED_*` environment variables; without them
its tests report Inconclusive, so it cannot run (or silently pass) outside the
hosted probe. Its 187 exact test identities are pinned in
[WebSurveyIntegrationBaseline.json](../eng/WebSurveyIntegrationBaseline.json),
and the same missing/duplicate/failed/skipped gate as the unit tests applies.
The probe script itself stays an orchestrator: it supports Web Survey only (Web
Enter has its own script) and dot-sources its stages from `eng\hosted\`:
`Initialize-HostedFixtures.ps1` seeds the synthetic related forms, source table
and report, `HostedHttp.ps1` holds the request helpers,
`Invoke-HostedMvcStages.ps1` runs the MVC, view, home and survey-entry checks,
and `Invoke-HostedBrowserStages.ps1` runs the Node/Playwright probes.
The response API checks run against LocalDB: the
shipped-default `/mvc` site (`SurveyAPIIntegration=false`) must return 404
without writing, and `/integrated` (enabled) must reject missing, malformed and
unknown `SurveyId` headers and persist POST, PUT and soft-DELETE requests. The
tests also send an authenticated safe request to each hosted ManagerService V1-V4
endpoint and check that missing and incorrect shared keys are rejected.
Representative DataService coverage reads the seeded soft-deleted response
through `GetSurveyAnswer` and checks its legacy login notice. Manager reads
also verify `GetSurveyInfo` and `GetSurveyAnswer` on V1-V4, V1
`GetOrganizationInfo`, V2/V3 `GetSurveyControlList`, and V4 organization
validation and survey listing
against the seeded organization, question and survey.
ManagerService V1 also publishes a synthetic single-view survey and rejects an
unknown organization. V1-V4 each publish a fresh two-view related hierarchy;
LocalDB checks the returned IDs, templates, organization, relationship and
exactly two inserted surveys with no new responses. On V1-V4, related
publishing rejects an unknown organization, missing root/child name, missing
or duplicate view, nonpositive view ID, missing root view, or missing field type without changing
survey or response rows. Related republishing rejects an unnamed child,
missing/duplicate view, nonpositive view ID or missing field type unchanged.
For V1-V4, injected child, source-table and parent-link write failures roll back
survey, response, source and datasource rows for both ordinary and SQL-project
publishing and republishing. Child source-read failures during ordinary and
SQL-project republishing, and SQL-project child datasource insert and update
failures, are also checked. Disabled enlistment in either connection is
rejected unchanged. SQL-project checks verify one datasource per new survey,
updated connection metadata, and updating legacy duplicate datasource rows.
Source tables are tested both with and without the `AllowUpdate` column.
These synthetic checks do not establish every database failure mode,
distributed-transaction configuration or deployment. An independent query checks the single-view returned ID,
persisted survey fields, organization and template, and verifies that the
rejected request inserted nothing. The tests then seed a synthetic response,
republishes the survey through V1-V4, and checks that its ID and response data
survive while each version changes the survey metadata and template. An unknown
key is rejected on V1. On V1-V4, the disabled owning organization's key and
another enabled organization's key are rejected; the latter also uses a
related-form payload. A valid key targeting a nonexistent survey is also
rejected on V1-V4 without creating it. Complete survey and response row
snapshots are compared before and after rejection. On V1-V4, a mixed-organization
related hierarchy is rejected unchanged, and a same-organization related
republish preserves its root and child IDs, relationship and existing response
rows. A V1 related republish adds one child; repeating it on V4 preserves the
new child ID and existing responses without duplicating the child. These checks
also add a grandchild through V2 and repeat through V3, preserving its ID,
parent and existing responses without duplication. V1 and V4 reject a
mixed-organization grandchild without changing hierarchy data. They use
synthetic data in disposable LocalDB, not every deployment.

The unit gate checks the exact parameterized test identities in
[WebSurveyTestBaseline.json](../eng/WebSurveyTestBaseline.json), not only the
195-test total. It includes an in-memory MVC HTTP route/authentication check
for the response API and confirms the API route is mapped only when
`SurveyAPIIntegration` is true. Contract tests also pin the expected operation
surface and legacy fault contract for ManagerService V1 through V4; these are
contract-shape checks, not live calls to every operation. The hosted
integration tests
also execute the representative version-specific reads listed above.
Missing, replaced, duplicate, failed and skipped results fail
the gate, even when a TRX summary claims success. Aborted runs and nonzero
runner exits also fail. Its
[failure-mode tests](../eng/tests/Test-WebSurveyTestResults.ps1) run before the
CI build. Keep identity changes and the runner's expected count under review
alongside intentional test changes; CI never regenerates the baseline.

The fast suite includes desktop/mobile numeric bounds and zero, English/French
numeric cultures, required/optional/read-only validation transitions, multi-page
answer preservation, and Unicode/quoted/multiline JSON with distinct siblings.

The workflow also restores and tests the frontend assets. It uses read-only
repository permissions and uploads no generated configuration, credentials,
databases, hosted packages, or logs. The synthetic checks do not validate
production credentials, live identity providers, SMTP, deployment, or
production hosting.

The scheduled [offline browser matrix](../../.github/workflows/web-survey-offline-ui.yml)
runs the desktop, mobile, manager and chart UI smokes in Chromium, Firefox and
WebKit on isolated Windows runners. These use synthetic local fixtures, local
assets and a loopback-only HTTP endpoint; browser routing is not a network
security boundary. They do not substitute for hosted service flows or
physical-device checks. For local matrix testing,
install the engine from
`eng\browser-tests` with `npx playwright install <engine>`. Set
`BROWSER_ENGINE` to `chromium`, `firefox` or `webkit`; it defaults to Edge.

The desktop and Survey Manager smokes wait until the masked input has focus
and its caret is at the first slot before typing. If that never happens, they
fail with the focus, selection, value and visibility state rather than a
mismatched value.

Both workflows restore frontend assets before running browsers. The generated
JavaScript and CSS are absent from a clean checkout; restoring only Playwright
is insufficient.

The [regression coverage ledger](REGRESSION.md) distinguishes current automated
checks from required release evidence. Passing the workflows is not a substitute
for completing its uncovered cases.

## Local checks

From a Windows PowerShell session with Visual Studio Build Tools, LocalDB,
SqlPackage, IIS Express, Edge, and Node.js available:

```powershell
npm ci --ignore-scripts
npm run assets:restore
npm run assets:test
.\eng\Initialize-Build.ps1
.\eng\Invoke-Build.ps1 -Repository WebSurvey -Configuration Release -Rebuild
.\eng\Invoke-WebSurveyTestBaseline.ps1 -Root C:\ei -WebSurveyDirectory . -OutputDirectory .\artifacts\tests\WebSurvey
Push-Location .\eng\browser-tests
npm ci --ignore-scripts
Pop-Location
node .\eng\browser-tests\web-survey-mobile-smoke.js
node .\eng\browser-tests\web-survey-desktop-smoke.js
node .\eng\browser-tests\web-survey-manager-smoke.js
node .\eng\browser-tests\web-survey-c3-smoke.js
```

The full hosted validation wrapper intentionally refuses to run outside a
GitHub-hosted Windows runner. For a local synthetic hosted run, the separate
`eng\Invoke-WebHostedWcfProbe.ps1` reads an existing HTTPS binding and uses an
isolated LocalDB fixture; it does not create or repair machine-wide bindings.
The default desktop browser is Edge. `-DesktopBrowserEngines` can extend the
desktop survey-entry and manager/report/export journeys to Firefox and WebKit;
the Android-emulated journey remains Edge. For example, with Release artifacts,
browser dependencies, and a valid binding already available on port 44302:

```powershell
.\eng\Invoke-WebHostedWcfProbe.ps1 -Product WebSurvey -HttpsPort 44302 `
    -DesktopBrowserEngines @('edge','firefox','webkit')
```

To iterate on `Epi.Web.IntegrationTests` alone, add `-IntegrationTestsOnly`. It
provisions the same stack, runs only the NUnit project and checks it against the
integration baseline, then tears the stack down (about three minutes, no
browsers).
The Workspace build guide documents the separate Survey API validation lane.

## Distributed transaction deployment validation

For a same-server SQL Server check, run the following with a Linux-container
Docker engine, Release artifacts, the schema DACPAC and an existing HTTPS
binding. The wrapper creates a SQL Server 2022 container with a random password
and loopback-only random port, runs the hosted probe against a disposable
database, and removes the container. The SQL Server image is downloaded if
needed. Publication traces record whether the ambient transaction was promoted;
the probe fails if no observation is available or promotion is observed.

```powershell
.\eng\Invoke-SqlServerContainerHostedProbe.ps1 -HttpsPort 44302 `
    -SurveyApiDirectory C:\path\to\SurveyAPI
```

The LocalDB and same-server container probes do not establish promotion or
MSDTC behavior across deployment hosts. On 2026-12-15, the container probe
observed 139 related-publication transactions without promotion using the
`4426e53db35961ac79fdae23b7c94a44ea043951` schema pin and SQL Server 2022
image digest `sha256:aa8b3d8c1fcfbc2613c30c9f47df4cdb83cca7d1af3793809be23d9268dc8aff`;
MSDTC was stopped. This is evidence for that configuration, not every
deployment. Before release, use an isolated IIS/WCF and SQL Server deployment
with synthetic data and the intended connection strings, service identities,
MSDTC configuration and network topology. Do not change shared or production
services for this check.

Confirm that the actual related-publication transaction is promoted, using SQL
Server transaction diagnostics and MSDTC monitoring while the request is in
progress; a successful request alone does not establish promotion. Capture
before-and-after survey, response, source and datasource snapshots. Verify
successful publish and republish, then inject failures after earlier writes
and confirm the complete snapshots are unchanged. Repeat across the intended
host boundaries and record the deployment configuration and results without
recording credentials. Treat unavailable promotion, MSDTC, or required
diagnostic permissions as blocked validation, not a pass.

## Updating the unit identity baseline

Only after reviewing intentional additions, removals or parameter changes,
extract identities from the corresponding successful TRX:

```powershell
[xml]$run = Get-Content -LiteralPath $reviewedTrx -Raw -Encoding UTF8
$identities = @($run.TestRun.TestDefinitions.UnitTest |
    ForEach-Object { $_.TestMethod.className + '.' + $_.name } |
    Sort-Object -CaseSensitive)
ConvertTo-Json -InputObject $identities |
    Set-Content -LiteralPath .\eng\WebSurveyTestBaseline.json -Encoding UTF8
```

Review the resulting diff, update the expected total when necessary, run
`eng\tests\Test-WebSurveyTestResults.ps1`, and rerun the unit baseline.

## Updating the integration identity baseline

The hosted integration tests use the same gate with
`eng\WebSurveyIntegrationBaseline.json`. After reviewing intentional additions,
removals or parameter changes, run
`eng\Invoke-WebHostedWcfProbe.ps1 -Product WebSurvey -HttpsPort <port> -SurveyApiDirectory <path> -IntegrationTestsOnly`;
the run fails on the identity mismatch but leaves a TRX under
`artifacts\tests\WebSurveyIntegration`. Extract the identities from that TRX with
the snippet above, writing to `eng\WebSurveyIntegrationBaseline.json`, review the
diff, and rerun the hosted probe.
