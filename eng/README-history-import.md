# History import and regression baselines

The Web Enter, Web Survey, and Survey API Git histories were rewritten beneath
`WebEnter/`, `WebSurvey/`, and `SurveyAPI/`. Rewriting paths changes commit IDs,
so the complete old-to-new commit maps are retained in `history-import-maps/`.
The source checkouts and their histories were left unchanged.

## Survey API history and fixture references

The 24-commit Survey API history was imported from
`jarz/Epi-Info-Survey-API` beneath `SurveyAPI/`. Its source tip
`b83228ff3ff0d58e7b147cb1ddbec9c1351debab` maps to
`961ec4b37d36aba02459ac61222adda15ae94ca1`; the complete mapping is
`history-import-maps/SurveyAPI-commit-map.txt`. Only the historical
`Epi.Web.SurveyAPI/App.Config` user-ID/password assignments were redacted in
the disposable import. For every source commit, all tracked paths and blobs
were checked; non-`App.Config` blobs are identical, and the imported config
matches the source config after replacing those assignments with
`[REDACTED]`.

The web products retain their distinct Survey API fixture states:

| Purpose | Original commit | Imported commit |
| --- | --- | --- |
| Web Enter synthetic and exhaustive | `8e513d42b5a32a633f9af9b541ebc28cbb19f15f` | `f16ec9a2f1efed558d59381ce8fbf81d578e1ae0` |
| Web Survey synthetic | `b1466aa4d4c4c4cb0b8316860091e80ddbc86073` | `6ca2fc779a03132be80b76ec5f65642e49739c8b` |

`eng/regression-baselines.json` records the source/import tree IDs and
redacted paths for both snapshots. The product workflows check out the mapped
monorepo commit into the short `API/` fixture checkout path to keep legacy
package paths within Windows path limits; the API files live under
`API/SurveyAPI/`. Build and hosted-probe runners accept that explicit
directory, so each product continues to exercise its original pinned API state
rather than silently using the current API.

## Web Enter regression references

There are two deliberately distinct Web Enter references:

| Purpose | Original commit | Imported commit |
| --- | --- | --- |
| Published package comparison | `fab697e797322d908e05f38484a67761f226f984` | `752f2e7ce2a1d15915bfb57ad1f4c7a868f9ce36` |
| Exhaustive browser differential | `9fc7a9d1d95511169f4829d4c8543ed065b20bd0` | `fc737425f267707ab58785676ca3c0076c0c3c31` |

`eng/regression-baselines.json` records both IDs and their original/imported
product tree IDs. The historical configurations included plaintext database
user/password values. In the imported history only, those values in `.config`
files were replaced with `[REDACTED]`. Product source, project files, tests, and
other baseline files are unchanged. The two comparison snapshots therefore
preserve the accepted source state except for that explicit credential
redaction; the original source IDs are provenance, not refs to check out.

`Build-WebEnterBaseline.ps1` resolves either original pin through the mapping,
creates a detached worktree at the imported commit, then restores and builds the
solution under `WebEnter/`. It records the actual imported commit alongside the
original requested ref. Do not collapse the package and exhaustive references,
silently advance either snapshot, or change comparison rules to make a run pass.

## Verification

For each historical Web Enter pin, compare the original tree to the mapped
`WebEnter` tree. The paths and modes must be identical; each changed blob must
be a `.config` file whose only changes are the documented value replacements.
Both mapped commits must remain reachable from the default branch. CI must build
both historical MVC/WCF packages, run the package comparison, and run all
three exhaustive browser shards against the mapped references.

The import audit checked every historical `.config` blob in Web Enter and Web
Survey and every historical Survey API `App.Config` for non-redacted user-ID
and password assignments before combining histories. It checked the pinned
product and API trees against their original root trees, allowing only the
documented redactions. The checked-in full commit maps provide the complete
provenance for all three rewritten product histories.
