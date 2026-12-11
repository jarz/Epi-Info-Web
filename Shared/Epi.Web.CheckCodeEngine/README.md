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
