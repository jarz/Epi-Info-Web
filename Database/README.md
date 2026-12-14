# Epi Info Web database

Shared SQL schema for Epi Info web products. The SQL project remains a separate
build and CI lane under `Database/`, with its SQL Server 2012 (`Sql110`) target.
Its history was imported from
[`jarz/Epi-Info-Database-Web`](https://github.com/jarz/Epi-Info-Database-Web);
the complete old-to-new commit map is in
[`database-history-import-map.txt`](../eng/database-history-import-map.txt),
and the original source revisions consumed by each product remain mapped in
[`database-schema-pins.json`](../eng/database-schema-pins.json).

See the [CI guide](docs/CI.md) for the SQL project build and validation scope.
