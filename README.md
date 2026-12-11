# Epi Info Web

This repository contains the two legacy Epi Info web products. Their application
solutions, dependency versions, CI lanes, and release artifacts remain separate.

- [Web Enter](WebEnter/README.md)
- [Web Survey](WebSurvey/README.md)
- [Regression baseline provenance](eng/README-history-import.md)

Each product's solution and build scripts live in its own directory. From a
workspace containing this repository, Database-Web, and Survey API checkouts,
use the Workspace build runner to select `WebEnter` or `WebSurvey`.

The original product histories were imported under their product directories.
Credential-shaped database values in historical `.config` files were replaced
with `[REDACTED]`; the old checkouts were not modified. See the baseline
provenance document before changing or regenerating the pinned comparisons.
