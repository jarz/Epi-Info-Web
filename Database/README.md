# Epi Info Web database

Shared SQL schema for Epi Info web products. The SQL project remains a separate
build and CI lane under `Database/`, with its SQL Server 2012 (`Sql110`) target.
Its history was imported from
[`jarz/Epi-Info-Database-Web`](https://github.com/jarz/Epi-Info-Database-Web);
the complete old-to-new commit map is in
[`database-history-import-map.txt`](../eng/database-history-import-map.txt),
and the active and historical source revisions remain mapped in
[`database-schema-pins.json`](../eng/database-schema-pins.json).

See the [CI guide](docs/CI.md) for the SQL project build and validation scope.

## Deployment planning

The opt-in [publish profile](IgnoreColumnOrder.publish.xml) ignores column
order across the database and enables SqlPackage's data-loss protection. For the
older Survey API schema, this avoids a `SurveyResponse` rebuild caused solely
by the position of the new nullable JSON columns. Existing columns keep their
order; check consumers that depend on column ordinals before using the profile.

For example, generate a report against the actual target without deploying:

```powershell
SqlPackage /Action:DeployReport "/SourceFile:<new-schema.dacpac>" `
  "/TargetConnectionString:<target-connection-string>" `
  "/Profile:Database\IgnoreColumnOrder.publish.xml" "/OutputPath:<report.xml>"
```

Run from the repository root, review the target-specific report and obtain
deployment approval separately. The profile does not select a target, run
automatically, or guarantee that other changes will not rebuild tables.
