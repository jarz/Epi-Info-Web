# Epi Info Web

This repository contains the Web Enter, Web Survey, and Survey API products.
Their application solutions, CI lanes, and release artifacts remain separate.
Web Enter and Web Survey share common NuGet version pins from
[eng/SharedWebProductPackages.props](eng/SharedWebProductPackages.props);
product-specific packages and Survey API dependencies remain separately pinned.

- [Web Enter](WebEnter/README.md)
- [Web Survey](WebSurvey/README.md)
- [Survey API](SurveyAPI/README.md)
- [Database schema](Database/README.md)
- [Regression baseline provenance](eng/README-history-import.md)

Each product's solution and build scripts live in its own directory. The shared
SQL project lives under `Database/` and retains its SQL Server 2012 (`Sql110`)
target. The product workflows export their pinned schema states from the
imported history; Survey API and Web Survey use the same schema revision. See
[database schema pin provenance](eng/database-schema-pins.json). From a
workspace containing this repository, use the Workspace build runner to select
`WebEnter`, `WebSurvey`, `SurveyApi`, or `Database`.

The original product histories were imported under their product directories,
and Database-Web history was imported under `Database/`. Credential-shaped
database values in historical product configuration files were replaced with
`[REDACTED]`; the old checkouts were not modified. See the baseline provenance
document before changing or regenerating the pinned comparisons.
