[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('WebEnter', 'WebSurvey')]
    [string]$Product,
    [Parameter(Mandatory)]
    [string]$BinaryDirectory
)

$ErrorActionPreference = 'Stop'
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$testDirectory = Join-Path ([IO.Path]::GetTempPath()) ("epi-checkcode-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testDirectory | Out-Null
try {
    foreach ($name in @('Epi.Web.CheckCodeEngine.dll', 'EpiInfo.Plugin.dll', 'CalithaLib.dll', 'GoldParserEngine.dll')) {
        $source = Join-Path $BinaryDirectory $name
        if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Missing $Product build dependency: $source" }
        Copy-Item -LiteralPath $source -Destination $testDirectory
    }
    $exe = Join-Path $testDirectory 'CharacterizeCheckCode.exe'
    & $compiler /nologo "/out:$exe" "/reference:$(Join-Path $testDirectory 'Epi.Web.CheckCodeEngine.dll')" `
        "/reference:$(Join-Path $testDirectory 'EpiInfo.Plugin.dll')" /reference:System.Xml.Linq.dll `
        (Join-Path $PSScriptRoot 'CharacterizeCheckCode.cs')
    if ($LASTEXITCODE -ne 0) { throw "CheckCode characterization compilation failed ($LASTEXITCODE)." }
    & $exe $Product
    if ($LASTEXITCODE -ne 0) { throw "$Product CheckCode characterization failed ($LASTEXITCODE)." }
}
finally {
    Remove-Item -LiteralPath $testDirectory -Recurse -Force
}
