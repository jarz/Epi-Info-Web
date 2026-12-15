$mvcModes = if ($EnvironmentOnly) { @() } else { @(@('mvc', 'external'), @('integrated', 'integrated')) }
foreach ($mode in $mvcModes) {
    $mvcRequest = [Net.HttpWebRequest]::Create("http://localhost:$httpPort/$($mode[0])/SyntheticWcfProbe/Check?surveyId=$surveyId&responseId=$responseId")
    $mvcRequest.Proxy = $null
    $mvcRequest.UserAgent = 'SyntheticIntegrationProbe'
    $mvcRequest.AllowAutoRedirect = $false
    $mvcRequest.Timeout = 30000
    try { $mvcResponse = $mvcRequest.GetResponse() }
    catch [Net.WebException] {
        if (-not $_.Exception.Response) { throw }
        $errorResponse = $_.Exception.Response
        try {
            $errorReader = New-Object IO.StreamReader $errorResponse.GetResponseStream()
            try { $errorBody = $errorReader.ReadToEnd() } finally { $errorReader.Dispose() }
            $title = [regex]::Match($errorBody, '<title>(.*?)</title>', 'Singleline').Groups[1].Value.Trim()
            throw "$Product $($mode[1]) MVC probe returned HTTP $([int]$errorResponse.StatusCode) (page title: $title)."
        }
        finally { $errorResponse.Dispose() }
    }
    try {
        $reader = New-Object IO.StreamReader $mvcResponse.GetResponseStream()
        try { $mvcBody = $reader.ReadToEnd() } finally { $reader.Dispose() }
        if ([int]$mvcResponse.StatusCode -ne 200) {
            throw "$Product $($mode[1]) MVC probe returned HTTP $([int]$mvcResponse.StatusCode), location $($mvcResponse.Headers['Location'])."
        }
        $mvcResult = $mvcBody | ConvertFrom-Json
        if ($mvcResult.mode -ne $mode[1] -or -not $mvcResult.present -or $mvcResult.missing) {
            throw "$Product $($mode[1]) MVC probe returned an unexpected response."
        }
    }
    finally { $mvcResponse.Dispose() }
    Write-Output "PASS: hosted $Product MVC $($mode[1]) mode reads synthetic data"
}
$viewTargets = $(
    # Alternate views at the same URL to catch view-location cache leakage between requests.
    foreach ($app in 'mvc', 'integrated') {
        $agents = if ($app -eq 'mvc') {
            'Desktop', 'Android', 'Desktop', 'iPad', 'Opera Mobi'
        } else {
            'iPad', 'Desktop', 'Opera Mobi', 'Desktop', 'Android'
        }
        foreach ($agent in $agents) {
            $marker = if ($agent -eq 'Desktop') { '<button type="submit" value="Log in"' }
                      else { '<button data-theme="submit2" type="submit" value="Log in"' }
            [pscustomobject]@{ Path = "/$app/Login/Index"; Agent = "SyntheticIntegrationProbe/$agent"; Marker = $marker }
        }
    }
)
$viewName = 'login'
if ($EnvironmentOnly) { $viewTargets = @() }
foreach ($viewTarget in $viewTargets) {
    $viewRequest = [Net.HttpWebRequest]::Create("http://localhost:$httpPort$($viewTarget.Path)")
    $viewRequest.Proxy = $null
    $viewRequest.UserAgent = $viewTarget.Agent
    $viewRequest.AllowAutoRedirect = $false
    $viewRequest.Timeout = 30000
    try { $viewResponse = $viewRequest.GetResponse() }
    catch [Net.WebException] {
        if (-not $_.Exception.Response) { throw }
        $errorResponse = $_.Exception.Response
        try {
            $errorReader = New-Object IO.StreamReader $errorResponse.GetResponseStream()
            try { $errorBody = $errorReader.ReadToEnd() } finally { $errorReader.Dispose() }
            $title = [regex]::Match($errorBody, '<title>(.*?)</title>', 'Singleline').Groups[1].Value.Trim()
            throw "$Product $($viewTarget.Path) for $($viewTarget.Agent) returned HTTP $([int]$errorResponse.StatusCode) (page title: $title)."
        }
        finally { $errorResponse.Dispose() }
    }
    try {
        $reader = New-Object IO.StreamReader $viewResponse.GetResponseStream()
        try { $viewBody = $reader.ReadToEnd() } finally { $reader.Dispose() }
        if ([int]$viewResponse.StatusCode -ne 200 -or !$viewBody.Contains($viewTarget.Marker)) {
            throw "$Product $($viewTarget.Path) did not render the expected $viewName view for $($viewTarget.Agent)."
        }
    }
    finally { $viewResponse.Dispose() }
    Write-Output "PASS: $Product $($viewTarget.Path) renders the expected $viewName view for $($viewTarget.Agent)"
}
