# Database-Web CI

The [local validation workflow](../.github/workflows/local-validation.yml)
rebuilds the SQL Server 2012 (`Sql110`) schema project on `windows-2022` and
verifies that it produces a nonempty DACPAC. The workflow, framework-reference
bootstrap, build runner, and output verification live in this repository; it
does not check out or pin Epi-Info-Workspace. It retains pinned GitHub Actions
and does not publish the DACPAC or deploy a database.

The runner restores the locked Microsoft .NET Framework 4.5.2 reference
assemblies into ignored `artifacts\scratch`, rebuilds the solution in Release,
and writes the DACPAC and logs under ignored `artifacts\`.

## Local validation

From the repository root in PowerShell, with Visual Studio Build Tools 2022
and the SQL Server Data Tools (SSDT) build workload installed:

```powershell
.\eng\Invoke-DatabaseBuild.ps1
```

The runner requires an available Visual Studio MSBuild installation and
downloads NuGet CLI 6.14.0 from the official NuGet distribution endpoint when
needed. It validates the executable's Microsoft Authenticode signature and
version before restoring the locked reference-assembly package. Outputs are
written to `artifacts\bin\Database\Release` and `artifacts\build`.

This is a compile-only schema check. It does not publish or deploy the DACPAC,
connect to SQL Server, or verify compatibility with production databases.
