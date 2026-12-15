[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('WebEnter')]
    [string]$Product,

    [ValidateRange(1024, 65535)]
    [int]$HttpsPort = 44300,

    [string]$BinaryDirectory,
    [string]$PublishedMvcDirectory,
    [string]$PublishedWcfDirectory,

    # Optional PowerShell script run against the live Web Enter environment before teardown. It receives
    # -Environment with the base URL, fixture IDs, synthetic credentials, ADO connection string, and mail pickup path.
    [string]$SuiteScript,
    [switch]$SkipBrowserProbe,
    # Host the environment without the WCF, MVC, view, forms, and browser assertions. Used to host an older
    # differential baseline that predates fixes those assertions guard.
    [switch]$EnvironmentOnly,
    [string]$SurveyApiDirectory
)

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this script with Windows PowerShell (powershell.exe), not PowerShell Core.'
}

$workspace = Split-Path $PSScriptRoot -Parent
$root = Split-Path $workspace -Parent
if ([string]::IsNullOrWhiteSpace($SurveyApiDirectory)) { $SurveyApiDirectory = Join-Path $root 'SurveyAPI' }
$repository = 'WebEnter'
$serviceFile = 'EWEDataService.svc'
$serviceContract = 'IEWEDataService'
$commonAssembly = 'Epi.Web.Enter.Common.dll'
$source = if ($PublishedWcfDirectory) { (Resolve-Path -LiteralPath $PublishedWcfDirectory).ProviderPath } else { Join-Path $root "$repository\Epi.Web.WCF.PublishServer" }
$bin = if ($BinaryDirectory) { (Resolve-Path -LiteralPath $BinaryDirectory).ProviderPath } else { Join-Path $workspace "artifacts\bin\$Product\Release" }
$serviceBin = if ($PublishedWcfDirectory) { Join-Path $source 'bin' } else { $bin }
$mvcSource = if ($PublishedMvcDirectory) { (Resolve-Path -LiteralPath $PublishedMvcDirectory).ProviderPath } else { Join-Path $root "$repository\Epi.Web" }
$mvcSourceBin = if ($PublishedMvcDirectory) { Join-Path $mvcSource 'bin' } else { $bin }
$databaseProbe = Join-Path $PSScriptRoot 'Invoke-SurveyApiDatabaseProbe.ps1'
$probeSource = Join-Path $PSScriptRoot 'probes\WebWcfClientProbe.cs'
$mvcProbeSource = Join-Path $PSScriptRoot 'probes\WebMvcWcfProbe.cs'
$enterBrowserProbe = Join-Path $workspace 'eng\browser-tests\web-enter-hosted.js'
$iis = 'C:\Program Files\IIS Express\iisexpress.exe'
$hostTemplate = 'C:\Program Files\IIS Express\config\templates\PersonalWebServer\applicationhost.config'
$localDb = Get-Command SqlLocalDB.exe -ErrorAction SilentlyContinue
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
$windowsPowerShell = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
foreach ($path in @(
    (Join-Path $source 'Global.asax'), (Join-Path $source $serviceFile),
    (Join-Path $source 'Web.config'), (Join-Path $bin 'Epi.Web.MVC.dll'),
    (Join-Path $bin $commonAssembly), (Join-Path $bin 'Epi.Web.WCF.SurveyHost.dll'),
    $probeSource, $mvcProbeSource, $databaseProbe, $iis, $hostTemplate, $vswhere, $windowsPowerShell
)) {
    if (-not (Test-Path -LiteralPath $path)) { throw "Required probe input not found: $path" }
}
if (-not (Test-Path -LiteralPath $enterBrowserProbe) -or
    -not (Test-Path -LiteralPath (Join-Path $workspace 'eng\browser-tests\node_modules\playwright\package.json'))) {
    throw 'Install the locked browser-test dependencies from eng\browser-tests before running the Web Enter browser probe.'
}
$nodeCommand = Get-Command node.exe -ErrorAction SilentlyContinue
if (-not $nodeCommand) { throw 'Node.js 20 or later is required for the Web Enter browser probe.' }
$nodeVersion = & $nodeCommand.Source --version
if ($LASTEXITCODE -ne 0 -or $nodeVersion -notmatch '^v(\d+)\.' -or [int]$Matches[1] -lt 20) {
    throw 'Node.js 20 or later is required for the Web Enter browser probe.'
}
if (-not $localDb) { throw 'SQL Server LocalDB is required.' }
if ($SuiteScript) {
    $SuiteScript = (Resolve-Path -LiteralPath $SuiteScript).ProviderPath
}

function Set-SuiteMailPickup([System.Xml.XmlDocument]$document, [string]$directory) {
    $configuration = $document.DocumentElement
    $net = $configuration.SelectSingleNode('system.net')
    if (-not $net) { $net = $configuration.AppendChild($document.CreateElement('system.net')) }
    $mail = $net.SelectSingleNode('mailSettings')
    if ($mail) { [void]$net.RemoveChild($mail) }
    $mail = $net.AppendChild($document.CreateElement('mailSettings'))
    $smtp = $mail.AppendChild($document.CreateElement('smtp'))
    $smtp.SetAttribute('deliveryMethod', 'SpecifiedPickupDirectory')
    $smtp.SetAttribute('from', 'synthetic-sender@example.test')
    $pickup = $smtp.AppendChild($document.CreateElement('specifiedPickupDirectory'))
    $pickup.SetAttribute('pickupDirectoryLocation', $directory)
    $appSettings = $document.SelectSingleNode('/configuration/appSettings')
    # ExceptionMessage.SendLogMessage mails every logged server exception; the exhaustive suite reads them back.
    foreach ($pair in @(@('EMAIL_FROM', 'synthetic-sender@example.test'), @('SMTP_HOST', 'localhost'),
        @('LOGGING_SEND_EMAIL_NOTIFICATION', 'true'), @('LOGGING_ADMIN_EMAIL_ADDRESS', 'exception-log@example.test'),
        @('LOGGING_EMAIL_SUBJECT', 'Web Enter exception'))) {
        $setting = $appSettings.SelectSingleNode("add[@key='$($pair[0])']")
        if (-not $setting) {
            $setting = $appSettings.AppendChild($document.CreateElement('add'))
            $setting.SetAttribute('key', $pair[0])
        }
        $setting.SetAttribute('value', $pair[1])
    }
}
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
$mailPickup = Join-Path $work 'mail'
$process = $null
$instance = $null
$database = $null
$fixtureDirectory = $null
$previousCallback = [Net.ServicePointManager]::ServerCertificateValidationCallback
$oldKey = [Environment]::GetEnvironmentVariable('EPI_SYNTHETIC_WCF_KEY', 'Process')

try {
    try {
        $ErrorActionPreference = 'Continue'
        $output = @(& $windowsPowerShell -NoLogo -NoProfile -ExecutionPolicy Bypass -File $databaseProbe `
            -SurveyApiDirectory $SurveyApiDirectory -KeepDatabase 2>&1)
        $databaseProbeExitCode = $LASTEXITCODE
    }
    finally { $ErrorActionPreference = 'Stop' }
    if ($databaseProbeExitCode -ne 0) {
        $output | ForEach-Object { Write-Output $_.ToString() }
        throw "Synthetic database probe failed ($databaseProbeExitCode)."
    }
    $databaseMatch = [regex]::Match(($output -join "`n"),
        '(?m)^Synthetic database retained: (EpiSurveyApiSynthetic_([0-9a-fA-F]{12})) on \((localdb)\)\\(EpiSurveyApiTest_\2)\s*$')
    $pathMatch = [regex]::Match(($output -join "`n"),
        '(?m)^Synthetic probe configuration and deployment log: (.+?)\s*$')
    if (-not $databaseMatch.Success) { throw 'Database probe did not report the expected isolated database.' }
    $database = $databaseMatch.Groups[1].Value
    $instance = $databaseMatch.Groups[4].Value
    $server = "(localdb)\$instance"
    if (-not $pathMatch.Success) { throw 'Database probe did not report the expected fixture directory.' }
    $expectedDirectory = Join-Path $workspace "artifacts\tests\SurveyApiDatabase\$($databaseMatch.Groups[2].Value)"
    if (-not [string]::Equals([IO.Path]::GetFullPath($pathMatch.Groups[1].Value),
        [IO.Path]::GetFullPath($expectedDirectory), [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Database probe returned an unexpected fixture path.'
    }
    $fixtureDirectory = $expectedDirectory
    $ado = "Data Source=$server;Initial Catalog=$database;Integrated Security=True;Connect Timeout=10"
    $connection = New-Object System.Data.SqlClient.SqlConnection $ado
    try {
        $connection.Open()
        $command = $connection.CreateCommand()
        $command.CommandText = "SELECT TOP (1) r.SurveyId, r.ResponseId FROM dbo.SurveyResponse r INNER JOIN dbo.SurveyMetaData s ON s.SurveyId = r.SurveyId WHERE s.SurveyName = 'Synthetic survey'"
        $reader = $command.ExecuteReader()
        try {
            if (-not $reader.Read()) { throw 'The synthetic fixture has no response.' }
            $surveyId = $reader.GetGuid(0).ToString()
            $responseId = $reader.GetGuid(1).ToString()
        }
        finally { $reader.Dispose() }
    }
    finally { $connection.Dispose() }

    [void][Reflection.Assembly]::LoadFrom((Join-Path $bin $commonAssembly))
    $probeConfigPath = Join-Path $fixtureDirectory 'SurveyApiDatabaseProbe.exe.config'
    if (-not (Test-Path -LiteralPath $probeConfigPath)) {
        throw "Synthetic database key configuration not found: $probeConfigPath"
    }
    $probeConfig = New-Object System.Xml.XmlDocument
    $probeConfig.Load($probeConfigPath)
    $passphrase = $probeConfig.SelectSingleNode("/configuration/appSettings/add[@key='KeyForConnectionStringPassphrase']").GetAttribute('value')
    $salt = $probeConfig.SelectSingleNode("/configuration/appSettings/add[@key='KeyForConnectionStringSalt']").GetAttribute('value')
    $vector = $probeConfig.SelectSingleNode("/configuration/appSettings/add[@key='KeyForConnectionStringVector']").GetAttribute('value')
    $keys = New-Object Epi.Web.Enter.Common.Security.KeyMaterial($passphrase, $salt, $vector)
    $crypto = [Epi.Web.Enter.Common.Security.Cryptography]
    $keyBytes = New-Object byte[] 32
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($keyBytes)
        $sharedKey = [BitConverter]::ToString($keyBytes).Replace('-', '')
    } finally { $rng.Dispose() }
    $entityAdo = $ado + ';MultipleActiveResultSets=True'
    $entity = 'metadata=res://*/Epi.Web.Model.csdl|res://*/Epi.Web.Model.ssdl|res://*/Epi.Web.Model.msl;provider=System.Data.SqlClient;provider connection string="' + $entityAdo + '"'

    New-Item -ItemType Directory -Path $siteBin -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $source 'Global.asax'), (Join-Path $source $serviceFile) -Destination $site
    Get-ChildItem -LiteralPath $serviceBin -Filter '*.dll' | Where-Object {
        $_.Name -notlike 'Microsoft.AI.*' -and
        $_.Name -notin @('Microsoft.ApplicationInsights.dll', 'Epi.Web.MVC.dll', 'Unity.Mvc3.dll', 'Microsoft.Web.Mvc.FixedDisplayModes.dll')
    } | Copy-Item -Destination $siteBin
    $config = New-Object System.Xml.XmlDocument
    $config.Load((Join-Path $source 'Web.config'))
    $entityName = 'EWEEntities'
    $adoName = 'EWEADO'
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

    . (Join-Path $PSScriptRoot 'hosted\Initialize-HostedFixtures.ps1')
    if ($SuiteScript) {
        New-Item -ItemType Directory -Path $mailPickup -Force | Out-Null
        Set-SuiteMailPickup $config $mailPickup
    }
    $config.Save((Join-Path $site 'Web.config'))

    $client = Join-Path $work 'WebWcfClientProbe.exe'
    Copy-Item -Path (Join-Path $bin '*.dll') -Destination $work
    $compilerArguments = @('/nologo', '/target:exe', "/out:$client", '/reference:System.dll', '/reference:System.Core.dll', '/reference:System.ServiceModel.dll', "/reference:$(Join-Path $work 'Epi.Web.MVC.dll')")
    $compilerArguments += @('/define:WEB_ENTER', "/reference:$(Join-Path $work $commonAssembly)")
    & $compiler @compilerArguments $probeSource
    if ($LASTEXITCODE -ne 0) { throw "Could not compile the $Product WCF client probe." }
    $clientConfig = @"
<?xml version="1.0" encoding="utf-8"?>
<configuration><system.serviceModel>
  <bindings><basicHttpBinding><binding name="secure"><security mode="Transport"/></binding></basicHttpBinding></bindings>
  <client><endpoint address="https://localhost:$HttpsPort/$serviceFile" binding="basicHttpBinding" bindingConfiguration="secure" contract="DataServiceClient.$serviceContract" name="SyntheticDataService"/></client>
</system.serviceModel></configuration>
"@
    [IO.File]::WriteAllText("$client.config", $clientConfig, [Text.UTF8Encoding]::new($false))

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
    $mvcCompilerArguments += '/define:WEB_ENTER'
    $mvcCompilerArguments += "/reference:$(Join-Path $mvcBin 'Epi.Web.Enter.Common.dll')"
    & $compiler @mvcCompilerArguments $mvcProbeSource
    if ($LASTEXITCODE -ne 0) { throw "Could not compile the $Product MVC probe." }
    [IO.File]::WriteAllText((Join-Path $mvcSite 'Global.asax'),
        '<%@ Application Inherits="SyntheticWebProbe.ProbeApplication" Language="C#" %>', [Text.UTF8Encoding]::new($false))
    $webApiVersion = [Reflection.AssemblyName]::GetAssemblyName((Join-Path $mvcBin 'System.Web.Http.dll')).Version.ToString()
    $webApiHostVersion = [Reflection.AssemblyName]::GetAssemblyName((Join-Path $mvcBin 'System.Web.Http.WebHost.dll')).Version.ToString()
    $httpFormattingVersion = [Reflection.AssemblyName]::GetAssemblyName((Join-Path $mvcBin 'System.Net.Http.Formatting.dll')).Version.ToString()
    $template = Join-Path $mvcSource 'Web.config'
    if (-not (Test-Path -LiteralPath $template)) { throw "$Product configuration template not found: $template" }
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
        @('SyntheticHttpFormattingVersion', $httpFormattingVersion)
    )
    $syntheticSettings += ,@('KeyForUserPasswordSalt', $passwordSalt)
    foreach ($pair in $syntheticSettings) {
        $setting = $appSettings.SelectSingleNode("add[@key='$($pair[0])']")
        if (-not $setting) {
            $setting = $mvcDocument.CreateElement('add')
            $setting.SetAttribute('key', $pair[0])
            [void]$appSettings.AppendChild($setting)
        }
        $setting.SetAttribute('value', $pair[1])
    }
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
    $endpoint.SetAttribute('contract', "DataServiceClient.$serviceContract")
    $endpoint.SetAttribute('name', 'SyntheticDataService')
    [void]$clientElement.AppendChild($endpoint)
    if ($SuiteScript) { Set-SuiteMailPickup $mvcDocument $mailPickup }
    $mvcDocument.Save((Join-Path $mvcSite 'Web.config'))
    Copy-Item -LiteralPath $mvcSite -Destination $integratedSite -Recurse
    $integratedConfig = New-Object System.Xml.XmlDocument
    $integratedConfig.Load((Join-Path $integratedSite 'Web.config'))
    $integratedConfig.SelectSingleNode("/configuration/appSettings/add[@key='INTEGRATED_SERVICE_MODE']").SetAttribute('value', 'true')
    $integratedConfig.Save((Join-Path $integratedSite 'Web.config'))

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
    foreach ($application in @(@('/mvc', $mvcSite), @('/integrated', $integratedSite))) {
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
        $request.Headers.Add('SOAPAction', "`"http://tempuri.org/$serviceContract/HasResponse`"")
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
    $lastServiceUnavailable = $null
    $lastWebException = $null
    do {
        if ($process.HasExited) { throw "IIS Express exited; see $stdout and $stderr." }
        try { $result = Invoke-Soap "https://localhost:$HttpsPort/$serviceFile" $soap }
        catch [Net.WebException] {
            $lastWebException = $_.Exception.ToString()
            if ([DateTime]::UtcNow -ge $deadline) { throw }
        }
        if ($result -and $result.Status -eq 503 -and [DateTime]::UtcNow -lt $deadline) {
            $lastServiceUnavailable = $result
            $result = $null
        }
        if (-not $result) { Start-Sleep -Milliseconds 250 }
    } while (-not $result -and [DateTime]::UtcNow -lt $deadline)
    if (-not $result -or $result.Status -ne 500 -or $result.Body -notmatch 'Access denied') {
        $body = if ($result) { $result.Body } elseif ($lastServiceUnavailable) { $lastServiceUnavailable.Body } else { '' }
        $status = if ($result) { $result.Status } elseif ($lastServiceUnavailable) { $lastServiceUnavailable.Status } else { 'no response' }
        $title = [regex]::Match($body, '<title>(.*?)</title>', 'Singleline').Groups[1].Value.Trim()
        $detail = ($body -replace '\s+', ' ').Trim()
        if ($detail.Length -gt 300) { $detail = $detail.Substring(0, 300) }
        $transport = ($lastWebException -replace '\s+', ' ').Trim()
        if ($transport.Length -gt 1000) { $transport = $transport.Substring(0, 1000) }
        $serverLogs = @()
        foreach ($log in @($stdout, $stderr)) {
            if (Test-Path -LiteralPath $log) { $serverLogs += Get-Content -LiteralPath $log -Tail 10 }
        }
        $serverDetail = ($serverLogs -join ' ' -replace '\s+', ' ').Trim()
        if ($serverDetail.Length -gt 1000) { $serverDetail = $serverDetail.Substring(0, 1000) }
        throw "Missing shared key did not produce the expected access-denied fault (status $status, page title: $title, response: $detail, last transport error: $transport, IIS logs: $serverDetail)."
    }
    Write-Output "PASS: hosted $Product WCF rejects a missing shared key"
    $httpSoap = $soap.Replace('<s:Body>', "<s:Header><DataServiceSharedKey xmlns=`"urn:epi-info:data-service-auth`">$sharedKey</DataServiceSharedKey></s:Header><s:Body>")
    $httpResult = Invoke-Soap "http://localhost:$httpPort/$serviceFile" $httpSoap
    if ($httpResult.Status -ne 404) { throw "Expected HTTP 404 from the HTTPS-only $Product WCF endpoint, got $($httpResult.Status)." }
    Write-Output "PASS: hosted $Product WCF rejects HTTP with a valid key (status $($httpResult.Status))"

    $env:EPI_SYNTHETIC_WCF_KEY = $sharedKey
    if (-not $EnvironmentOnly) {
        & $client $surveyId $responseId $thumbprint $HttpsPort.ToString()
        if ($LASTEXITCODE -ne 0) { throw "$Product WCF client probe failed ($LASTEXITCODE)." }
    }

    . (Join-Path $PSScriptRoot 'hosted\Invoke-HostedMvcStages.ps1')
    . (Join-Path $PSScriptRoot 'hosted\Invoke-HostedSignInAndBrowserStages.ps1')

    if ($SuiteScript) {
        $suiteEnvironment = [pscustomobject]@{
            BaseUrl = "http://localhost:$httpPort"
            HttpsPort = $HttpsPort
            SurveyId = $surveyId
            ResponseId = $responseId
            ReportId = [string]$reportId
            RelatedChildId = [string]$relatedChildId
            UserName = $syntheticUser
            Password = $syntheticPassword
            PasswordSalt = $passwordSalt
            AdoConnectionString = $ado
            MailPickupDirectory = $mailPickup
            WorkDirectory = $work
            BinaryDirectory = $bin
            MvcSite = $mvcSite
            IntegratedSite = $integratedSite
            ServiceSite = $site
        }
        & $SuiteScript -Environment $suiteEnvironment
        Write-Output "PASS: Web Enter suite script completed: $SuiteScript"
    }
}
finally {
    [Environment]::SetEnvironmentVariable('EPI_SYNTHETIC_WCF_KEY', $oldKey, 'Process')
    [Net.ServicePointManager]::ServerCertificateValidationCallback = $previousCallback
    try {
        if ($process -and -not $process.HasExited) {
            Stop-Process -Id $process.Id
            $process.WaitForExit()
        }
    }
    finally {
        [System.Data.SqlClient.SqlConnection]::ClearAllPools()
        try {
            if ($instance) {
                try {
                    $master = New-Object System.Data.SqlClient.SqlConnection "Data Source=$server;Initial Catalog=master;Integrated Security=True;Connect Timeout=10"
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
        finally {
            if ($fixtureDirectory -and (Test-Path -LiteralPath $fixtureDirectory)) {
                Remove-Item -LiteralPath $fixtureDirectory -Recurse -Force
            }
            if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
        }
    }
}
