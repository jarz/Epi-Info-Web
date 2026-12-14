# Shared CheckCodeEngine C# sources

This directory contains the byte-identical C# implementation sources shared by
Web Enter and Web Survey. Both legacy MSBuild projects import
`Epi.Web.CheckCodeEngine.Shared.props` and compile these files into their own
`Epi.Web.CheckCodeEngine` assembly. There is no shared binary dependency.

The following six rule implementations remain product-specific:

- `Rule_Context.cs`
- `Rules/Functions/Rule_SystemDate.cs`
- `Rules/Rule_Assign.cs`
- `Rules/Rule_Call.cs`
- `Rules/Rule_GoTo.cs`
- `Rules/Rule_Subroutine_Statement.cs`

Assembly metadata remains product-local. In particular, each project keeps its
own `Properties/AssemblyInfo.cs`. The product project files, `app.config`,
grammar resources, and vendor DLLs also remain under `WebEnter/` and
`WebSurvey/`.

Desktop and mobile JavaScript runtimes remain product-owned and are not
combined in this extraction.

The synthetic CI lanes run `tests/Invoke-Characterization.ps1` against each
product's built assembly and `tests/browser-characterization.cjs` against its
desktop and mobile runtime variants. These characterize existing differences,
including legacy quote handling; they are not a claim that those outputs are
safe or correct. The checks do not replace the pinned regression baselines.

Notable observed behavior in these fixtures:

- Web Enter omits field type 3, while Web Survey defines it as a textbox and
  recognizes command and mirror fields.
- Web Enter's generated textbox and multiline definitions do not escape
  embedded double quotes; a textbox newline is also emitted literally.
  Web Survey replaces the tested double quote and newline.
- COLOR generates a wrapper background assignment in Web Enter but a `color`
  variable assignment in Web Survey.
- The standalone Web Survey mobile compatibility script throws when assigning
  a number without a global `NumberSep`; it is not the runtime loaded by the
  current respondent layouts.

Run the characterization after building a product in Release and restoring its
browser-test dependencies:

```powershell
.\Shared\Epi.Web.CheckCodeEngine\tests\Invoke-Characterization.ps1 -Product WebEnter -BinaryDirectory .\WebEnter\artifacts\bin\WebEnter\Release
node .\Shared\Epi.Web.CheckCodeEngine\tests\browser-characterization.cjs WebEnter
```

Use `WebSurvey` and its corresponding build directory to test Web Survey.
