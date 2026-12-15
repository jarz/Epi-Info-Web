[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('WebSurvey')]
    [string]$Product,

    [ValidateRange(1024, 65535)]
    [int]$HttpsPort = 44300,

    [string]$BinaryDirectory,
    [string]$PublishedMvcDirectory,
    [string]$PublishedWcfDirectory,

    # Engines used for hosted desktop entry and manager/report/export probes; mobile emulation remains Edge.
    [ValidateSet('edge', 'firefox', 'webkit')]
    [string[]]$DesktopBrowserEngines = @('edge'),
    # Historical Survey API fixture directory for CI regression builds.
    [string]$SurveyApiDirectory,
    # Web Survey development loop: provision the stack, run only the NUnit integration tests (incremental build), and clean up.
    [switch]$IntegrationTestsOnly
)

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this script with Windows PowerShell (powershell.exe), not PowerShell Core.'
}

$workspace = Split-Path $PSScriptRoot -Parent
$root = Split-Path $workspace -Parent
if ([string]::IsNullOrWhiteSpace($SurveyApiDirectory)) { $SurveyApiDirectory = Join-Path $root 'SurveyAPI' }
$serviceFile = 'SurveyDataService.svc'
$source = if ($PublishedWcfDirectory) { (Resolve-Path -LiteralPath $PublishedWcfDirectory).ProviderPath } else { Join-Path $root 'WebSurvey\Epi.Web.WCF.PublishServer' }
$bin = if ($BinaryDirectory) { (Resolve-Path -LiteralPath $BinaryDirectory).ProviderPath } else { Join-Path $workspace "artifacts\bin\$Product\Release" }
$serviceBin = if ($PublishedWcfDirectory) { Join-Path $source 'bin' } else { $bin }
$mvcSource = if ($PublishedMvcDirectory) { (Resolve-Path -LiteralPath $PublishedMvcDirectory).ProviderPath } else { Join-Path $root 'WebSurvey\Epi.Web' }
$mvcSourceBin = if ($PublishedMvcDirectory) { Join-Path $mvcSource 'bin' } else { $bin }
$databaseProbe = Join-Path $PSScriptRoot 'Invoke-SurveyApiDatabaseProbe.ps1'
$integrationRunner = Join-Path $PSScriptRoot 'Invoke-WebSurveyIntegrationTests.ps1'
$mvcProbeSource = Join-Path $PSScriptRoot 'probes\WebMvcWcfProbe.cs'
$browserProbe = Join-Path $workspace 'eng\browser-tests\web-survey-answer-entry.js'
$desktopBrowserProbe = Join-Path $workspace 'eng\browser-tests\web-survey-desktop-hosted.js'
$managerBrowserProbe = Join-Path $workspace 'eng\browser-tests\web-survey-manager-report-export.js'
$iis = 'C:\Program Files\IIS Express\iisexpress.exe'
$hostTemplate = 'C:\Program Files\IIS Express\config\templates\PersonalWebServer\applicationhost.config'
$localDb = Get-Command SqlLocalDB.exe -ErrorAction SilentlyContinue
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$windowsPowerShell = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
foreach ($path in @(
    (Join-Path $source 'Global.asax'), (Join-Path $source $serviceFile),
    (Join-Path $source 'Web.config'), (Join-Path $bin 'Epi.Web.MVC.dll'),
    (Join-Path $bin 'Epi.Web.Common.dll'), (Join-Path $bin 'Epi.Web.WCF.SurveyHost.dll'),
    $mvcProbeSource, $databaseProbe, $integrationRunner, $iis, $hostTemplate, $vswhere, $windowsPowerShell
)) {
    if (-not (Test-Path -LiteralPath $path)) { throw "Required probe input not found: $path" }
}
if (-not (Test-Path -LiteralPath $browserProbe) -or
    -not (Test-Path -LiteralPath $desktopBrowserProbe) -or
    -not (Test-Path -LiteralPath $managerBrowserProbe) -or
    -not (Test-Path -LiteralPath (Join-Path $workspace 'eng\browser-tests\node_modules\playwright\package.json'))) {
    throw 'Install the locked browser-test dependencies from eng\browser-tests before running the Web Survey probe.'
}
$nodeCommand = Get-Command node.exe -ErrorAction SilentlyContinue
if (-not $nodeCommand) { throw 'Node.js 20 or later is required for the Web Survey browser probes.' }
$nodeVersion = & $nodeCommand.Source --version
if ($LASTEXITCODE -ne 0 -or $nodeVersion -notmatch '^v(\d+)\.' -or [int]$Matches[1] -lt 20) {
    throw 'Node.js 20 or later is required for the Web Survey browser probes.'
}
$containerConnection = [Environment]::GetEnvironmentVariable('EPI_SYNTHETIC_SQL_CONNECTION', 'Process')
if (-not $localDb -and -not $containerConnection) { throw 'SQL Server LocalDB is required.' }
$vs = & $vswhere -latest -products '*' -property installationPath
if ($LASTEXITCODE -ne 0 -or -not $vs) { throw 'Visual Studio Build Tools were not found.' }
$compiler = Join-Path $vs 'MSBuild\Current\Bin\Roslyn\csc.exe'
if (-not (Test-Path -LiteralPath $compiler)) { throw "C# compiler not found: $compiler" }
if (Get-NetTCPConnection -LocalPort $HttpsPort -State Listen -ErrorAction SilentlyContinue) {
    throw "HTTPS port $HttpsPort is already in use."
}
$binding = & netsh.exe http show sslcert "ipport=0.0.0.0:$HttpsPort" 2>&1
if ($LASTEXITCODE -ne 0) { throw "Could not read the HTTPS binding on port $HttpsPort." }
$match = [regex]::Match(($binding -join "`n"), 'Certificate Hash\s*:\s*([0-9a-fA-F]{40})')
if (-not $match.Success) { throw "No certificate is bound to HTTPS port $HttpsPort." }
$thumbprint = $match.Groups[1].Value.ToUpperInvariant()
# The X509Store API avoids depending on the Cert: drive, which is missing when launched through Volta.
$certificate = $null
foreach ($storeLocation in 'LocalMachine', 'CurrentUser') {
    $store = New-Object System.Security.Cryptography.X509Certificates.X509Store 'My', $storeLocation
    try {
        $store.Open('ReadOnly')
        $certificate = $store.Certificates | Where-Object Thumbprint -eq $thumbprint | Select-Object -First 1
    } finally { $store.Close() }
    if ($certificate) { break }
}
if (-not $certificate) { throw "The bound certificate is unavailable in the My store." }

$id = [guid]::NewGuid().ToString('N')
$work = Join-Path $workspace "artifacts\tests\${Product}Hosted\$id"
$site = Join-Path $work 'site'
$siteBin = Join-Path $site 'bin'
$mvcSite = Join-Path $work 'mvc'
$mvcBin = Join-Path $mvcSite 'bin'
$integratedSite = Join-Path $work 'integrated'
$process = $null
$instance = $null
$database = $null
$fixtureDirectory = $null
$promotionTrace = $null
$previousCallback = [Net.ServicePointManager]::ServerCertificateValidationCallback
$oldKey = [Environment]::GetEnvironmentVariable('EPI_SYNTHETIC_WCF_KEY', 'Process')
$oldBrowserEngine = [Environment]::GetEnvironmentVariable('BROWSER_ENGINE', 'Process')
$hostedTestVariables = 'EPI_HOSTED_PORT', 'EPI_HOSTED_HTTP_PORT', 'EPI_HOSTED_SQL_CONNECTION', 'EPI_HOSTED_THUMBPRINT',
    'EPI_HOSTED_ORGANIZATION_KEY', 'EPI_HOSTED_PUBLISHER_KEY', 'EPI_HOSTED_ADMIN_KEY',
    'EPI_HOSTED_FOREIGN_ORGANIZATION_KEY', 'EPI_HOSTED_SURVEY_ID', 'EPI_HOSTED_RESPONSE_ID'
. (Join-Path $PSScriptRoot 'hosted\HostedHttp.ps1')
. (Join-Path $PSScriptRoot 'hosted\Initialize-HostedFixtures.ps1')

# Seeds the second organization used by cross-organization checks; safe to call repeatedly.
function Initialize-ForeignOrganization {
    if ($script:foreignOrganizationKey) { return $script:foreignOrganizationKey }
    $key = [guid]::NewGuid()
    $connection = New-Object System.Data.SqlClient.SqlConnection $ado
    try {
        $connection.Open()
        $command = $connection.CreateCommand()
        $command.CommandText = @'
INSERT dbo.Organization (OrganizationKey, Organization, IsEnabled, IsHostOrganization)
VALUES (@key, 'Synthetic other organization', 1, 0);
'@
        [void]$command.Parameters.AddWithValue('@key', $crypto::Encrypt($key.ToString(), $keys))
        if ($command.ExecuteNonQuery() -ne 1) { throw 'Could not insert the other synthetic organization.' }
    }
    finally { $connection.Dispose() }
    $script:foreignOrganizationKey = $key
    return $key
}

# Runs Epi.Web.IntegrationTests against the stack this script provisioned. The tests read the stack
# description from EPI_HOSTED_* variables (plus EPI_SYNTHETIC_WCF_KEY); all are removed again afterwards.
function Invoke-HostedIntegrationTests {
    param([switch]$Incremental)

    $foreignOrganizationKey = Initialize-ForeignOrganization

    $values = @{
        EPI_HOSTED_PORT = $HttpsPort.ToString()
        EPI_HOSTED_HTTP_PORT = $httpPort.ToString()
        EPI_HOSTED_SQL_CONNECTION = $ado
        EPI_HOSTED_THUMBPRINT = $thumbprint
        EPI_HOSTED_ORGANIZATION_KEY = $organizationKey
        EPI_HOSTED_PUBLISHER_KEY = $publisherKey
        EPI_HOSTED_ADMIN_KEY = $testAdminKey.ToString()
        EPI_HOSTED_FOREIGN_ORGANIZATION_KEY = $foreignOrganizationKey.ToString('D')
        EPI_HOSTED_SURVEY_ID = $surveyId
        EPI_HOSTED_RESPONSE_ID = $responseId
    }
    $runnerArguments = @()
    if ($Incremental) { $runnerArguments += '-Incremental' }
    try {
        foreach ($name in $values.Keys) { [Environment]::SetEnvironmentVariable($name, $values[$name], 'Process') }
        $env:EPI_SYNTHETIC_WCF_KEY = $sharedKey
        & {
            $ErrorActionPreference = 'Continue'
            & $windowsPowerShell -NoLogo -NoProfile -ExecutionPolicy Bypass -File $integrationRunner @runnerArguments 2>&1 |
                ForEach-Object { Write-Output "$_" }
        }
        $integrationExitCode = $LASTEXITCODE
    }
    finally {
        foreach ($name in $hostedTestVariables) { [Environment]::SetEnvironmentVariable($name, $null, 'Process') }
    }
    if ($integrationExitCode -ne 0) { throw "Web Survey hosted integration tests failed ($integrationExitCode)." }
}

try {
    $output = @(& {
        $ErrorActionPreference = 'Continue'
        & $windowsPowerShell -NoLogo -NoProfile -ExecutionPolicy Bypass -File $databaseProbe `
            -SurveyApiDirectory $SurveyApiDirectory -KeepDatabase 2>&1 | ForEach-Object { "$_" }
    })
    if ($LASTEXITCODE -ne 0) {
        $output | ForEach-Object { Write-Output $_ }
        throw "Synthetic database probe failed ($LASTEXITCODE)."
    }
    $databasePattern = if ($containerConnection) {
        '(?m)^Synthetic database retained: (EpiSurveyApiSynthetic_([0-9a-fA-F]{12})) on (?:127\.0\.0\.1|localhost),[0-9]+\s*$'
    } else {
        '(?m)^Synthetic database retained: (EpiSurveyApiSynthetic_([0-9a-fA-F]{12})) on \(localdb\)\\(EpiSurveyApiTest_\2)\s*$'
    }
    $databaseMatch = [regex]::Match(($output -join "`n"), $databasePattern)
    $pathMatch = [regex]::Match(($output -join "`n"),
        '(?m)^Synthetic probe configuration and deployment log: (.+?)\s*$')
    if (-not $databaseMatch.Success) { throw 'Database probe did not report the expected isolated database.' }
    $database = $databaseMatch.Groups[1].Value
    if ($containerConnection) {
        $connectionBuilder = New-Object System.Data.SqlClient.SqlConnectionStringBuilder $containerConnection
        $server = $connectionBuilder['Data Source']
    } else {
        $instance = $databaseMatch.Groups[3].Value
        $server = "(localdb)\$instance"
    }
    if (-not $pathMatch.Success) { throw 'Database probe did not report the expected fixture directory.' }
    $expectedDirectory = Join-Path $workspace "artifacts\tests\SurveyApiDatabase\$($databaseMatch.Groups[2].Value)"
    if (-not [string]::Equals([IO.Path]::GetFullPath($pathMatch.Groups[1].Value),
        [IO.Path]::GetFullPath($expectedDirectory), [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Database probe returned an unexpected fixture path.'
    }
    $fixtureDirectory = $expectedDirectory
    if ($containerConnection) {
        $connectionBuilder['Initial Catalog'] = $database
        $ado = $connectionBuilder.get_ConnectionString()
    } else {
        $ado = "Data Source=$server;Initial Catalog=$database;Integrated Security=True;Connect Timeout=10"
    }
    $connection = New-Object System.Data.SqlClient.SqlConnection $ado
    try {
        $connection.Open()
        $command = $connection.CreateCommand()
        $command.CommandText = @'
SELECT TOP (1) r.SurveyId, r.ResponseId, s.UserPublishKey, o.OrganizationKey
FROM dbo.SurveyResponse r
INNER JOIN dbo.SurveyMetaData s ON s.SurveyId = r.SurveyId
INNER JOIN dbo.Organization o ON o.OrganizationId = s.OrganizationId
WHERE s.SurveyName = 'Synthetic survey'
  AND CONVERT(nvarchar(max), r.ResponseXML) LIKE '%<Answer>updated</Answer>%'
'@
        $reader = $command.ExecuteReader()
        try {
            if (-not $reader.Read()) { throw 'The synthetic fixture has no response.' }
            $surveyId = $reader.GetGuid(0).ToString()
            $responseId = $reader.GetGuid(1).ToString()
            $publisherKey = $reader.GetGuid(2).ToString()
            $encryptedOrganizationKey = $reader.GetString(3)
        }
        finally { $reader.Dispose() }
        $fixtures = Initialize-HostedFixtures -Connection $connection -SurveyId $surveyId
        $relatedRootId = $fixtures.RelatedRootId
        $relatedChildId = $fixtures.RelatedChildId
        $reportId = $fixtures.ReportId
        Write-Output 'PASS: seeded a synthetic mobile date question'
        Write-Output 'PASS: seeded synthetic related parent and child surveys'
        Write-Output 'PASS: seeded synthetic report and gadget fixture'
    }
    finally { $connection.Dispose() }

    [void][Reflection.Assembly]::LoadFrom((Join-Path $bin 'Epi.Web.Common.dll'))
    $probeConfigPath = Join-Path $fixtureDirectory 'SurveyApiDatabaseProbe.exe.config'
    if (-not (Test-Path -LiteralPath $probeConfigPath)) {
        throw "Synthetic database key configuration not found: $probeConfigPath"
    }
    $probeConfig = New-Object System.Xml.XmlDocument
    $probeConfig.Load($probeConfigPath)
    $keys = New-Object Epi.Web.Common.Security.KeyMaterial(
        $probeConfig.SelectSingleNode("/configuration/appSettings/add[@key='KeyForConnectionStringPassphrase']").GetAttribute('value'),
        $probeConfig.SelectSingleNode("/configuration/appSettings/add[@key='KeyForConnectionStringSalt']").GetAttribute('value'),
        $probeConfig.SelectSingleNode("/configuration/appSettings/add[@key='KeyForConnectionStringVector']").GetAttribute('value'))
    $tokenKeys = [Epi.Web.Common.Security.KeyMaterial]::Generate()
    $crypto = [Epi.Web.Common.Security.Cryptography]
    $organizationKey = $crypto::Decrypt($encryptedOrganizationKey, $keys)
    $testAdminKey = [guid]::NewGuid()
    $encryptedTestAdminKey = $crypto::Encrypt($testAdminKey.ToString(), $keys)
    $keyBytes = New-Object byte[] 32
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($keyBytes)
        $sharedKey = [BitConverter]::ToString($keyBytes).Replace('-', '')
        $rng.GetBytes($keyBytes)
        $managerKey = [Convert]::ToBase64String($keyBytes)
    } finally { $rng.Dispose() }
    $entity = 'metadata=res://*/Epi.Web.Model.csdl|res://*/Epi.Web.Model.ssdl|res://*/Epi.Web.Model.msl;provider=System.Data.SqlClient;provider connection string="' + $ado + '"'

    New-Item -ItemType Directory -Path $siteBin -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $source 'Global.asax'), (Join-Path $source $serviceFile) -Destination $site
    Get-ChildItem -LiteralPath $serviceBin -Filter '*.dll' | Where-Object {
        $_.Name -notlike 'Microsoft.AI.*' -and
        $_.Name -notin @('Microsoft.ApplicationInsights.dll', 'Epi.Web.MVC.dll', 'Unity.Mvc3.dll', 'Microsoft.Web.Mvc.FixedDisplayModes.dll')
    } | Copy-Item -Destination $siteBin
    $config = New-Object System.Xml.XmlDocument
    $config.Load((Join-Path $source 'Web.config'))
    $entityName = 'EIWSEntities'
    $adoName = 'EIWSADO'
    $entityNode = $config.SelectSingleNode("/configuration/connectionStrings/add[@name='$entityName']")
    $adoNode = $config.SelectSingleNode("/configuration/connectionStrings/add[@name='$adoName']")
    if (-not $entityNode -or -not $adoNode) {
        throw "The $Product WCF host template must declare $entityName and $adoName."
    }
    $entityNode.SetAttribute('connectionString', $crypto::Encrypt($entity, $keys))
    $adoNode.SetAttribute('connectionString', $crypto::Encrypt($ado, $keys))
    foreach ($pair in @(
        @('KeyForConnectionStringPassphrase', $keys.Passphrase),
        @('KeyForConnectionStringSalt', $keys.Salt),
        @('KeyForConnectionStringVector', $keys.Vector),
        @('DataServiceSharedKey', $sharedKey)
    )) {
        $config.SelectSingleNode("/configuration/appSettings/add[@key='$($pair[0])']").SetAttribute('value', $pair[1])
    }
    $config.Save((Join-Path $site 'Web.config'))

    Copy-Item -Path (Join-Path $bin '*.dll') -Destination $work

    New-Item -ItemType Directory -Path $mvcBin -Force | Out-Null
    foreach ($directory in @('Scripts', 'Content', 'Views')) {
        Copy-Item -LiteralPath (Join-Path $mvcSource $directory) -Destination $mvcSite -Recurse
    }
    Get-ChildItem -LiteralPath $mvcSourceBin -Filter '*.dll' | Where-Object {
        $_.Name -notlike 'Microsoft.AI.*' -and $_.Name -ne 'Microsoft.ApplicationInsights.dll'
    } | Copy-Item -Destination $mvcBin
    $mvcProbeAssembly = Join-Path $mvcBin 'SyntheticWebMvcWcfProbe.dll'
    $mvcCompilerArguments = @('/nologo', '/target:library', "/out:$mvcProbeAssembly",
        '/reference:System.dll', '/reference:System.Core.dll', '/reference:System.Configuration.dll',
        '/reference:System.Web.dll', '/reference:System.Web.Routing.dll', '/reference:System.ServiceModel.dll',
        "/reference:$(Join-Path $mvcBin 'Epi.Web.MVC.dll')", "/reference:$(Join-Path $mvcBin 'Epi.Web.WCF.SurveyService.dll')",
        "/reference:$(Join-Path $mvcBin 'System.Web.Mvc.dll')")
    & $compiler @mvcCompilerArguments $mvcProbeSource
    if ($LASTEXITCODE -ne 0) { throw "Could not compile the $Product MVC probe." }
    [IO.File]::WriteAllText((Join-Path $mvcSite 'Global.asax'),
        '<%@ Application Inherits="SyntheticWebProbe.ProbeApplication" Language="C#" %>', [Text.UTF8Encoding]::new($false))
    $webApiVersion = [Reflection.AssemblyName]::GetAssemblyName((Join-Path $mvcBin 'System.Web.Http.dll')).Version.ToString()
    $webApiHostVersion = [Reflection.AssemblyName]::GetAssemblyName((Join-Path $mvcBin 'System.Web.Http.WebHost.dll')).Version.ToString()
    $httpFormattingVersion = [Reflection.AssemblyName]::GetAssemblyName((Join-Path $mvcBin 'System.Net.Http.Formatting.dll')).Version.ToString()
    $template = Join-Path $mvcSource 'Web.config'
    if (-not (Test-Path -LiteralPath $template)) { throw "$Product configuration template not found: $template" }
    foreach ($wcfServiceFile in @(
        $serviceFile,
        'SurveyManagerService.svc',
        'SurveyManagerServicev2.svc',
        'SurveyManagerServiceV3.svc',
        'SurveyManagerServiceV4.svc'
    )) {
        $sourceServiceFile = Join-Path $mvcSource $wcfServiceFile
        if (-not (Test-Path -LiteralPath $sourceServiceFile)) {
            throw "Required Web Survey WCF endpoint file is missing: $sourceServiceFile"
        }
        Copy-Item -LiteralPath $sourceServiceFile -Destination $mvcSite
    }
    $mvcDocument = New-Object System.Xml.XmlDocument
    $mvcDocument.Load($template)
    $appSettings = $mvcDocument.SelectSingleNode('/configuration/appSettings')
    $templateSettings = New-Object System.Collections.Specialized.NameValueCollection
    foreach ($setting in $appSettings.SelectNodes('add')) {
        $templateSettings.Add($setting.GetAttribute('key'), $setting.GetAttribute('value'))
    }
    try {
        $crypto::ValidateConfiguration($templateSettings)
        throw "The unconfigured $Product template accepted missing key material."
    }
    catch [System.Management.Automation.MethodInvocationException] {
        if ($_.Exception.InnerException -isnot [System.Configuration.ConfigurationErrorsException] -or
            $_.Exception.InnerException.Message -notmatch 'Missing required appSettings: KeyForConnectionStringPassphrase') {
            throw
        }
    }
    Write-Output "PASS: unconfigured $Product template rejects missing key material"
    $syntheticSettings = @(
        @('INTEGRATED_SERVICE_MODE', 'false'),
        @('ENDPOINT_USED', 'SyntheticDataService'),
        @('KeyForConnectionStringPassphrase', $keys.Passphrase),
        @('KeyForConnectionStringSalt', $keys.Salt),
        @('KeyForConnectionStringVector', $keys.Vector),
        @('DataServiceSharedKey', $sharedKey),
        @('SyntheticCertificateThumbprint', $thumbprint),
        @('SyntheticHttpsPort', $HttpsPort.ToString()),
        @('SyntheticWebApiVersion', $webApiVersion),
        @('SyntheticWebApiHostVersion', $webApiHostVersion),
        @('SyntheticHttpFormattingVersion', $httpFormattingVersion),
        @('TokenPassPhrase', $tokenKeys.Passphrase),
        @('TokenSaltValue', $tokenKeys.Salt),
        @('TokenInitVector', $tokenKeys.Vector),
        @('AdminKey', $encryptedTestAdminKey),
        @('SyntheticManagerKey', $managerKey),
        @('CUSTOM_THEME', 'CLASSIC'),
        @('SHOW_HOME_LOGO', 'true'),
        @('HOME_LOGO_PATH', 'https://synthetic.invalid/home-logo.png'),
        @('FOOTER_LOGO_PATH', 'https://synthetic.invalid/footer-logo.png'),
        @('OMNITURE_IS_ENABLED', 'true'),
        @('OMNITURE_TOPIC_LEVEL_JS', 'https://synthetic.invalid/metrics/topic.js'),
        @('OMNITURE_S_CODE_JS', 'https://synthetic.invalid/metrics/s_code.js'),
        @('OMNITURE_METRIC_URL', 'https://synthetic.invalid/metrics/pixel.gif'),
        @('OMNITURE_CHANNEL_NAME', 'SyntheticSurvey'),
        @('OMNITURE_LEVEL_1', 'SyntheticLevel1'),
        @('OMNITURE_LEVEL_2', 'SyntheticLevel2'),
        @('OMNITURE_LEVEL_3', 'SyntheticLevel3'),
        @('ResponseURL', 'https://synthetic.invalid/responses/'),
        @('SurveyAPIIntegration', 'false'),
        @('ReportURL', '/mvc/Report/'),
        @('Report_API_URL', '')
    )
    foreach ($pair in $syntheticSettings) {
        $setting = $appSettings.SelectSingleNode("add[@key='$($pair[0])']")
        if (-not $setting) {
            $setting = $mvcDocument.CreateElement('add')
            $setting.SetAttribute('key', $pair[0])
            [void]$appSettings.AppendChild($setting)
        }
        $setting.SetAttribute('value', $pair[1])
    }
    $entityName = 'EIWSEntities'
    $adoName = 'EIWSADO'
    foreach ($pair in @(@($entityName, $entity), @($adoName, $ado))) {
        $connectionSetting = $mvcDocument.SelectSingleNode("/configuration/connectionStrings/add[@name='$($pair[0])']")
        if (-not $connectionSetting) { throw "$Product template lacks connection string $($pair[0])." }
        $connectionSetting.SetAttribute('connectionString', $crypto::Encrypt($pair[1], $keys))
    }
    $serviceModel = $mvcDocument.SelectSingleNode('/configuration/system.serviceModel')
    $clientElement = $serviceModel.SelectSingleNode('client')
    if (-not $clientElement) {
        $clientElement = $mvcDocument.CreateElement('client')
        [void]$serviceModel.AppendChild($clientElement)
    }
    $endpoint = $mvcDocument.CreateElement('endpoint')
    $endpoint.SetAttribute('address', "https://localhost:$HttpsPort/$serviceFile")
    $endpoint.SetAttribute('binding', 'basicHttpBinding')
    $endpoint.SetAttribute('bindingConfiguration', 'SecureDataService')
    $endpoint.SetAttribute('contract', 'DataServiceClient.IDataService')
    $endpoint.SetAttribute('name', 'SyntheticDataService')
    [void]$clientElement.AppendChild($endpoint)
    if ($containerConnection) {
        $promotionTrace = Join-Path $work 'publication-transactions.log'
        $diagnostics = $mvcDocument.CreateElement('system.diagnostics')
        $trace = $mvcDocument.CreateElement('trace')
        $trace.SetAttribute('autoflush', 'true')
        $listeners = $mvcDocument.CreateElement('listeners')
        $traceListener = $mvcDocument.CreateElement('add')
        $traceListener.SetAttribute('name', 'SyntheticPublicationTrace')
        $traceListener.SetAttribute('type', 'System.Diagnostics.TextWriterTraceListener')
        $traceListener.SetAttribute('initializeData', $promotionTrace)
        [void]$listeners.AppendChild($traceListener)
        [void]$trace.AppendChild($listeners)
        [void]$diagnostics.AppendChild($trace)
        [void]$mvcDocument.DocumentElement.AppendChild($diagnostics)
    }
    $mvcDocument.Save((Join-Path $mvcSite 'Web.config'))
    Copy-Item -LiteralPath $mvcSite -Destination $integratedSite -Recurse
    $integratedConfig = New-Object System.Xml.XmlDocument
    $integratedConfig.Load((Join-Path $integratedSite 'Web.config'))
    if ($containerConnection) {
        [void]$integratedConfig.DocumentElement.RemoveChild($integratedConfig.SelectSingleNode('/configuration/system.diagnostics'))
    }
    $integratedConfig.SelectSingleNode("/configuration/appSettings/add[@key='INTEGRATED_SERVICE_MODE']").SetAttribute('value', 'true')
    $integratedConfig.SelectSingleNode("/configuration/appSettings/add[@key='CUSTOM_THEME']").SetAttribute('value', 'BLUE')
    $integratedConfig.SelectSingleNode("/configuration/appSettings/add[@key='ReportURL']").SetAttribute('value', '/integrated/Report/')
    # /mvc keeps the shipped default so one run covers the response API both disabled and enabled.
    $integratedConfig.SelectSingleNode("/configuration/appSettings/add[@key='SurveyAPIIntegration']").SetAttribute('value', 'true')
    $integratedConfig.Save((Join-Path $integratedSite 'Web.config'))

    $applications = @(@('/mvc', $mvcSite), @('/integrated', $integratedSite))
    $unenlistedAdo = "$ado;Enlist=False"
    $unenlistedEntity = 'metadata=res://*/Epi.Web.Model.csdl|res://*/Epi.Web.Model.ssdl|res://*/Epi.Web.Model.msl;provider=System.Data.SqlClient;provider connection string="' + $unenlistedAdo + '"'
    foreach ($variant in @(
        @{ Path = '/no-entity-enlist'; Setting = $entityName; Value = $unenlistedEntity },
        @{ Path = '/no-ado-enlist'; Setting = $adoName; Value = $unenlistedAdo }
    )) {
        $variantSite = Join-Path $work $variant.Path.TrimStart('/')
        Copy-Item -LiteralPath $mvcSite -Destination $variantSite -Recurse
        $variantConfig = New-Object System.Xml.XmlDocument
        $variantConfig.Load((Join-Path $variantSite 'Web.config'))
        if ($containerConnection) {
            [void]$variantConfig.DocumentElement.RemoveChild($variantConfig.SelectSingleNode('/configuration/system.diagnostics'))
        }
        $variantConnection = $variantConfig.SelectSingleNode("/configuration/connectionStrings/add[@name='$($variant.Setting)']")
        $variantConnection.SetAttribute('connectionString', $crypto::Encrypt($variant.Value, $keys))
        $removeConnection = $variantConfig.CreateElement('remove')
        $removeConnection.SetAttribute('name', $variant.Setting)
        [void]$variantConnection.ParentNode.InsertBefore($removeConnection, $variantConnection)
        foreach ($pair in @(@($entityName, $entity), @($adoName, $ado))) {
            $expectedConnection = if ($pair[0] -eq $variant.Setting) { $variant.Value } else { $pair[1] }
            $encryptedConnection = $variantConfig.SelectSingleNode("/configuration/connectionStrings/add[@name='$($pair[0])']").GetAttribute('connectionString')
            if ($crypto::Decrypt($encryptedConnection, $keys) -cne $expectedConnection) {
                throw "Synthetic $($variant.Path) connection configuration is invalid."
            }
        }
        $variantConfig.Save((Join-Path $variantSite 'Web.config'))
        $applications += ,@($variant.Path, $variantSite)
    }

    $listener = New-Object System.Net.Sockets.TcpListener ([Net.IPAddress]::Loopback), 0
    $listener.Start()
    $httpPort = $listener.LocalEndpoint.Port
    $listener.Stop()
    $apphost = New-Object System.Xml.XmlDocument
    $apphost.Load($hostTemplate)
    $siteNode = $apphost.SelectSingleNode('/configuration/system.applicationHost/sites/site')
    if (-not $siteNode) { throw 'IIS Express applicationHost template contains no site node.' }
    $siteNode.SetAttribute('name', 'SyntheticWebWcf')
    $siteNode.SelectSingleNode('application/virtualDirectory').SetAttribute('physicalPath', $site)
    foreach ($application in $applications) {
        $mvcApplication = $apphost.CreateElement('application')
        $mvcApplication.SetAttribute('path', $application[0])
        $mvcDirectory = $apphost.CreateElement('virtualDirectory')
        $mvcDirectory.SetAttribute('path', '/')
        $mvcDirectory.SetAttribute('physicalPath', $application[1])
        [void]$mvcApplication.AppendChild($mvcDirectory)
        [void]$siteNode.AppendChild($mvcApplication)
    }
    $bindings = $siteNode.SelectSingleNode('bindings')
    $bindings.RemoveAll()
    foreach ($bindingEntry in @(@('http', $httpPort), @('https', $HttpsPort))) {
        $node = $apphost.CreateElement('binding')
        $node.SetAttribute('protocol', $bindingEntry[0])
        $node.SetAttribute('bindingInformation', ":$($bindingEntry[1]):localhost")
        [void]$bindings.AppendChild($node)
    }
    $hostPath = Join-Path $work 'applicationhost.config'
    $apphost.Save($hostPath)
    $stdout = Join-Path $work 'iis.stdout.log'
    $stderr = Join-Path $work 'iis.stderr.log'
    $process = Start-Process -FilePath $iis -ArgumentList @("`"/config:$hostPath`"", '/site:SyntheticWebWcf', '/systray:false', '/trace:error') -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr

    $pinName = 'WebCertificatePin' + $id
    $pinSource = @"
using System;
using System.Net;
using System.Net.Security;
using System.Security.Cryptography.X509Certificates;
public static class $pinName {
    public static RemoteCertificateValidationCallback Callback { get { return Validate; } }
    public static bool Validate(object sender, X509Certificate certificate, X509Chain chain, SslPolicyErrors errors) {
        var request = sender as HttpWebRequest;
        return request != null && request.RequestUri.Host == "localhost" && request.RequestUri.Port == $HttpsPort && certificate != null
            && String.Equals(certificate.GetCertHashString(), "$thumbprint", StringComparison.OrdinalIgnoreCase);
    }
}
"@
    $pinType = Add-Type -TypeDefinition $pinSource -PassThru
    [Net.ServicePointManager]::ServerCertificateValidationCallback = $pinType.GetProperty('Callback').GetValue($null, $null)
    $soap = "<s:Envelope xmlns:s=`"http://schemas.xmlsoap.org/soap/envelope/`"><s:Body><HasResponse xmlns=`"http://tempuri.org/`"><SurveyId>$surveyId</SurveyId><ResponseId>$responseId</ResponseId></HasResponse></s:Body></s:Envelope>"
    function Invoke-Soap([string]$url, [string]$body) {
        $request = [Net.HttpWebRequest]::Create($url)
        $request.Proxy = $null
        $request.Timeout = 5000
        $request.Method = 'POST'
        $request.ContentType = 'text/xml; charset=utf-8'
        $request.Headers.Add('SOAPAction', '"http://tempuri.org/IDataService/HasResponse"')
        $bytes = [Text.Encoding]::UTF8.GetBytes($body)
        $request.ContentLength = $bytes.Length
        $stream = $request.GetRequestStream()
        try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
        try { $response = $request.GetResponse() }
        catch [Net.WebException] {
            if (-not $_.Exception.Response) { throw }
            $response = $_.Exception.Response
        }
        try {
            $reader = New-Object IO.StreamReader $response.GetResponseStream()
            try { return [pscustomobject]@{ Status = [int]$response.StatusCode; Body = $reader.ReadToEnd() } }
            finally { $reader.Dispose() }
        }
        finally { $response.Dispose() }
    }

    $deadline = [DateTime]::UtcNow.AddSeconds(35)
    $result = $null
    do {
        if ($process.HasExited) { throw "IIS Express exited; see $stdout and $stderr." }
        try { $result = Invoke-Soap "https://localhost:$HttpsPort/$serviceFile" $soap }
        catch [Net.WebException] { if ([DateTime]::UtcNow -ge $deadline) { throw } }
        if ($result -and $result.Status -eq 503 -and [DateTime]::UtcNow -lt $deadline) { $result = $null }
        if (-not $result) { Start-Sleep -Milliseconds 250 }
    } while (-not $result -and [DateTime]::UtcNow -lt $deadline)
    if (-not $result -or $result.Status -ne 500 -or $result.Body -notmatch 'Access denied') {
        $title = [regex]::Match($result.Body, '<title>(.*?)</title>', 'Singleline').Groups[1].Value.Trim()
        throw "Missing shared key did not produce the expected access-denied fault (status $($result.Status), page title: $title)."
    }
    Write-Output "PASS: hosted $Product WCF rejects a missing shared key"
    $httpSoap = $soap.Replace('<s:Body>', "<s:Header><DataServiceSharedKey xmlns=`"urn:epi-info:data-service-auth`">$sharedKey</DataServiceSharedKey></s:Header><s:Body>")
    $httpResult = Invoke-Soap "http://localhost:$httpPort/$serviceFile" $httpSoap
    if ($httpResult.Status -ne 404) { throw "Expected HTTP 404 from the HTTPS-only $Product WCF endpoint, got $($httpResult.Status)." }
    Write-Output "PASS: hosted $Product WCF rejects HTTP with a valid key (status $($httpResult.Status))"

    $env:EPI_SYNTHETIC_WCF_KEY = $sharedKey
    if ($IntegrationTestsOnly) {
        Invoke-HostedIntegrationTests -Incremental
        Write-Output 'PASS: hosted integration tests completed (-IntegrationTestsOnly skipped the remaining stages)'
        return
    }
    # DataService, ManagerService V1-V4, publishing and response Web API coverage lives in Epi.Web.IntegrationTests.
    Invoke-HostedIntegrationTests
    if ($containerConnection) {
        if (-not (Test-Path -LiteralPath $promotionTrace)) { throw 'Publication transaction trace was not written.' }
        $promotionLines = @(Get-Content -LiteralPath $promotionTrace | Where-Object { $_ -match '^Related publication distributed transaction: (True|False)$' })
        if ($promotionLines.Count -eq 0) { throw 'No related publication transaction was observed.' }
        if ($promotionLines -contains 'Related publication distributed transaction: True') {
            throw 'A related publication transaction was promoted; validate MSDTC in an isolated deployment.'
        }
        Write-Output "PASS: $($promotionLines.Count) related publication transactions observed without promotion"
    }

    . (Join-Path $PSScriptRoot 'hosted\Invoke-HostedMvcStages.ps1')
    . (Join-Path $PSScriptRoot 'hosted\Invoke-HostedBrowserStages.ps1')

    $rootService = "https://localhost:$HttpsPort/integrated/$serviceFile"
    $rootUnauthorized = Invoke-Soap $rootService $soap
    if ($rootUnauthorized.Status -ne 500 -or $rootUnauthorized.Body -notmatch 'Access denied') {
        throw 'The Web Survey configuration did not reject an unauthenticated service request.'
    }
    $rootAuthorized = Invoke-Soap $rootService $httpSoap
    if ($rootAuthorized.Status -ne 200 -or $rootAuthorized.Body -notmatch '<HasResponseResult>true</HasResponseResult>') {
        throw "The Web Survey configuration did not authorize the synthetic service request (status $($rootAuthorized.Status))."
    }
    $rootHttp = Invoke-Soap "http://localhost:$httpPort/integrated/$serviceFile" $httpSoap
    if ($rootHttp.Status -ne 404) {
        throw "The Web Survey configuration did not reject HTTP service transport (status $($rootHttp.Status))."
    }
    Write-Output 'PASS: Web Survey configuration enforces HTTPS and shared-key authorization'
}
finally {
    [Environment]::SetEnvironmentVariable('EPI_SYNTHETIC_WCF_KEY', $oldKey, 'Process')
    [Environment]::SetEnvironmentVariable('BROWSER_ENGINE', $oldBrowserEngine, 'Process')
    [Net.ServicePointManager]::ServerCertificateValidationCallback = $previousCallback
    try {
        if ($process -and -not $process.HasExited) {
            Stop-Process -Id $process.Id
            $process.WaitForExit()
        }
        if ($promotionTrace -and (Test-Path -LiteralPath $promotionTrace)) {
            $observed = @(Get-Content -LiteralPath $promotionTrace | Where-Object { $_ -match '^Related publication distributed transaction: (True|False)$' })
            Write-Output "Publication transaction observations: $($observed.Count); promoted: $(($observed | Where-Object { $_ -eq 'Related publication distributed transaction: True' }).Count)."
        }
    }
    finally {
        [System.Data.SqlClient.SqlConnection]::ClearAllPools()
        try {
            if ($instance -or ($containerConnection -and $database)) {
                try {
                    $masterAdo = if ($containerConnection) { $containerConnection } else { "Data Source=$server;Initial Catalog=master;Integrated Security=True;Connect Timeout=10" }
                    $master = New-Object System.Data.SqlClient.SqlConnection $masterAdo
                    try {
                        $master.Open()
                        $command = $master.CreateCommand()
                        $command.CommandText = "IF DB_ID(@name) IS NOT NULL BEGIN ALTER DATABASE [$database] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [$database]; END"
                        [void]$command.Parameters.AddWithValue('@name', $database)
                        [void]$command.ExecuteNonQuery()
                    }
                    finally { $master.Dispose() }
                }
                finally {
                    if ($instance) {
                        try {
                            & $localDb.Source stop $instance
                            if ($LASTEXITCODE -ne 0) { throw "Could not stop the isolated LocalDB instance $instance." }
                        }
                        finally {
                            & $localDb.Source delete $instance
                            if ($LASTEXITCODE -ne 0) { throw "Could not delete the isolated LocalDB instance $instance." }
                        }
                    }
                }
            }
        }
        finally {
            if ($fixtureDirectory -and (Test-Path -LiteralPath $fixtureDirectory)) {
                Remove-Item -LiteralPath $fixtureDirectory -Recurse -Force
            }
            if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
        }
    }
}
