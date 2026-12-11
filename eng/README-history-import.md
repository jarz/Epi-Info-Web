# History import and regression baselines

The Web Enter and Web Survey Git histories were rewritten into `WebEnter/` and
`WebSurvey/`. Rewriting paths changes commit IDs, so the complete old-to-new
commit maps are retained in `history-import-maps/`. The source checkouts and
their histories were left unchanged.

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

The import audit checked every historical `.config` blob in both products for
non-redacted `User ID`, `UID`, `Password`, and `Pwd` assignments before
combining histories. It also checked the pinned Enter trees against the
original root trees. The checked-in full commit maps provide the complete
provenance for both rewritten product histories.
