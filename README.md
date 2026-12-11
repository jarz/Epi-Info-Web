# Epi Info Web

This repository contains the Web Enter, Web Survey, and Survey API products.
Their application solutions, CI lanes, and release artifacts remain separate.
Web Enter and Web Survey share common NuGet version pins from
[eng/SharedWebProductPackages.props](eng/SharedWebProductPackages.props);
product-specific packages and Survey API dependencies remain separately pinned.

- [Web Enter](WebEnter/README.md)
- [Web Survey](WebSurvey/README.md)
- [Survey API](SurveyAPI/README.md)
- [Regression baseline provenance](eng/README-history-import.md)

Each product's solution and build scripts live in its own directory. From a
workspace containing this repository and Database-Web, use the Workspace build
runner to select `WebEnter`, `WebSurvey`, or `SurveyApi`.

The original product histories were imported under their product directories.
Credential-shaped database values in historical configuration files were
replaced with `[REDACTED]`; the old checkouts were not modified. See the
baseline provenance document before changing or regenerating the pinned
comparisons.
