function Get-FormsProbeResponse([Net.HttpWebRequest]$request, [string]$step) {
    try { return $request.GetResponse() }
    catch [Net.WebException] {
        $response = $_.Exception.Response
        if (-not $response) { throw }
        try {
            $reader = New-Object IO.StreamReader $response.GetResponseStream()
            try { $html = $reader.ReadToEnd() } finally { $reader.Dispose() }
            $title = [regex]::Match($html, '<title>(.*?)</title>', 'Singleline').Groups[1].Value
            throw "$step returned HTTP $([int]$response.StatusCode) (page title: $([Net.WebUtility]::HtmlDecode($title)))."
        }
        finally { $response.Dispose() }
    }
}

$formsApps = if ($EnvironmentOnly) { @() } else { @('/mvc', '/integrated') }
foreach ($appPath in $formsApps) {
    foreach ($valid in $false, $true) {
        $cookies = New-Object Net.CookieContainer
        $login = [Net.HttpWebRequest]::Create("http://localhost:$httpPort$appPath/Login/Index")
        $login.Proxy = $null
        $login.UserAgent = 'SyntheticIntegrationProbe'
        $login.AllowAutoRedirect = $false
        $login.Timeout = 30000
        $login.Method = 'POST'
        $login.CookieContainer = $cookies
        $login.ContentType = 'application/x-www-form-urlencoded'
        $submittedPassword = if ($valid) { $syntheticPassword } else { 'not-the-synthetic-password' }
        $name = [uri]::EscapeDataString($syntheticUser)
        $body = [Text.Encoding]::UTF8.GetBytes("UserName=$name&Password=$submittedPassword")
        $login.ContentLength = $body.Length
        $stream = $login.GetRequestStream()
        try { $stream.Write($body, 0, $body.Length) } finally { $stream.Dispose() }
        $response = Get-FormsProbeResponse $login "$appPath Forms POST (valid=$valid)"
        try {
            $ticket = $response.Cookies['.ASPXAUTH']
            if ($valid) {
                if ([int]$response.StatusCode -ne 302 -or -not $response.Headers['Location'] -or
                    -not $ticket -or $ticket.Expires -ne [DateTime]::MinValue) {
                    throw "$appPath accepted no nonpersistent forms ticket for the synthetic user."
                }
            }
            else {
                $reader = New-Object IO.StreamReader $response.GetResponseStream()
                try { $html = $reader.ReadToEnd() } finally { $reader.Dispose() }
                if ([int]$response.StatusCode -ne 200 -or $ticket -or
                    $html -notmatch 'The email or password you entered is incorrect') {
                    throw "$appPath did not reject the invalid synthetic password as expected."
                }
            }
        }
        finally { $response.Dispose() }

        $check = [Net.HttpWebRequest]::Create("http://localhost:$httpPort$appPath/SyntheticWcfProbe/SignInSession")
        $check.Proxy = $null
        $check.UserAgent = 'SyntheticIntegrationProbe'
        $check.AllowAutoRedirect = $false
        $check.Timeout = 30000
        $check.CookieContainer = $cookies
        $response = Get-FormsProbeResponse $check "$appPath Forms session check (valid=$valid)"
        try {
            if ($valid) {
                $reader = New-Object IO.StreamReader $response.GetResponseStream()
                try { $identity = $reader.ReadToEnd() | ConvertFrom-Json } finally { $reader.Dispose() }
                if ([int]$response.StatusCode -ne 200 -or $identity.name -cne $syntheticUser -or
                    $identity.email -cne $syntheticUser -or -not $identity.hasUserId) {
                    throw "$appPath did not retain the synthetic identity and session."
                }
            }
            elseif ([int]$response.StatusCode -ne 302) {
                throw "$appPath allowed an anonymous request after the rejected password."
            }
        }
        finally { $response.Dispose() }
    }
    Write-Output "PASS: Web Enter $appPath accepts the synthetic password, rejects the wrong password, and retains the signed-in session"
}

$env:EPI_SYNTHETIC_WEBENTER_USER = $syntheticUser
$env:EPI_SYNTHETIC_WEBENTER_PASSWORD = $syntheticPassword
try {
    $browserExitCode = 0
    if (-not $SkipBrowserProbe -and -not $EnvironmentOnly) {
        try {
            $ErrorActionPreference = 'Continue'
            $browserOutput = @(& $nodeCommand.Source $enterBrowserProbe "http://localhost:$httpPort" $surveyId $reportId 2>&1)
            $browserExitCode = $LASTEXITCODE
        }
        finally { $ErrorActionPreference = 'Stop' }
        $browserOutput | ForEach-Object { Write-Output $_ }
    }
}
finally {
    Remove-Item Env:EPI_SYNTHETIC_WEBENTER_USER -ErrorAction SilentlyContinue
    Remove-Item Env:EPI_SYNTHETIC_WEBENTER_PASSWORD -ErrorAction SilentlyContinue
}
if ($browserExitCode -ne 0) {
    throw "Web Enter hosted Playwright probe failed ($browserExitCode)."
}
