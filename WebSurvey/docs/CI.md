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
probes cover survey response entry and manager report/export behavior. The
hosted probe also exercises the response API against LocalDB: the
shipped-default `/mvc` site (`SurveyAPIIntegration=false`) must return 404
without writing, and `/integrated` (enabled) must reject missing, malformed and
unknown `SurveyId` headers and persist POST, PUT and soft-DELETE requests. It
also sends an authenticated safe request to each hosted ManagerService V1-V4
endpoint and checks that missing and incorrect shared keys are rejected.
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
For V1-V4, injected child and source-table write failures roll back survey,
response, source and datasource rows for both ordinary and SQL-project
publishing and republishing. Disabled enlistment in either connection is
rejected unchanged. SQL-project checks verify one datasource per new survey,
updated connection metadata, and updating legacy duplicate datasource rows.
Source tables are tested both with and without the `AllowUpdate` column.
These synthetic checks do not establish every database failure mode,
distributed-transaction configuration or deployment. An independent query checks the single-view returned ID,
persisted survey fields, organization and template, and verifies that the
rejected request inserted nothing. The probe then seeds a synthetic response,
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
contract-shape checks, not live calls to every operation. The hosted probe
also executes the representative version-specific reads listed above.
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

The Workspace build guide documents the separate Survey API validation lane.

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
