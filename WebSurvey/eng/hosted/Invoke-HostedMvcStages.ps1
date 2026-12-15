# HTTP-level stages of the hosted Web Survey run: MVC probe, view rendering, survey info, home page and
# survey entry. Dot-sourced by Invoke-WebHostedWcfProbe.ps1, which supplies $Product, $httpPort,
# $surveyId, $responseId, $ado and the HostedHttp.ps1 helpers.

foreach ($mode in @(@('mvc', 'external'), @('integrated', 'integrated'))) {
    $mvcRequest = New-HostedRequest "http://localhost:$httpPort/$($mode[0])/SyntheticWcfProbe/Check?surveyId=$surveyId&responseId=$responseId" 'SyntheticIntegrationProbe'
    $mvcResponse = Get-HostedResponse $mvcRequest "$Product $($mode[1]) MVC probe"
    try {
        $mvcBody = Read-HostedBody $mvcResponse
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

$viewRequest = New-HostedRequest "http://localhost:$httpPort/integrated/SyntheticHome" 'SyntheticIntegrationProbe'
$viewResponse = Get-HostedResponse $viewRequest "$Product /integrated/SyntheticHome for SyntheticIntegrationProbe"
try {
    $viewBody = Read-HostedBody $viewResponse
    if ([int]$viewResponse.StatusCode -ne 200 -or !$viewBody.Contains('Epi Info Web Survey')) {
        throw "$Product /integrated/SyntheticHome did not render the expected home view for SyntheticIntegrationProbe."
    }
}
finally { $viewResponse.Dispose() }
Write-Output "PASS: $Product /integrated/SyntheticHome renders the expected home view for SyntheticIntegrationProbe"

$surveyInfoRequest = New-HostedRequest "http://localhost:$httpPort/integrated/SyntheticWcfProbe/SurveyInfo?surveyId=$surveyId"
$surveyInfoResponse = Get-HostedResponse $surveyInfoRequest 'Web Survey synthetic metadata probe'
try {
    $surveyInfo = Read-HostedBody $surveyInfoResponse | ConvertFrom-Json
    if ([int]$surveyInfoResponse.StatusCode -ne 200 -or !$surveyInfo.active) {
        throw "Web Survey synthetic survey is not active (start $($surveyInfo.startDate), close $($surveyInfo.closingDate))."
    }
}
finally { $surveyInfoResponse.Dispose() }
Write-Output 'PASS: integrated Web Survey facade reads an active synthetic survey'

$desktopAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36'
$mobileAgent = 'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 Chrome/120.0 Mobile Safari/537.36'
$surveyPageCases = @(
    [pscustomobject]@{ Application = 'mvc'; UserAgent = $desktopAgent; Stylesheet = 'Content/css/epistyle.css' },
    [pscustomobject]@{ Application = 'mvc'; UserAgent = $mobileAgent; Stylesheet = 'Content/css/MobileEpiStyle.css' },
    [pscustomobject]@{ Application = 'integrated'; UserAgent = $desktopAgent; Stylesheet = 'Content/css/epistyle-blue.css' },
    [pscustomobject]@{ Application = 'integrated'; UserAgent = $mobileAgent; Stylesheet = 'Content/css/mobile-epistyle-blue.css' }
)

foreach ($homeCase in $surveyPageCases) {
    $homeUrl = "http://localhost:$httpPort/$($homeCase.Application)/Home/$surveyId"
    $homeRequest = New-HostedRequest $homeUrl $homeCase.UserAgent
    $homeResponse = Get-HostedResponse $homeRequest "Web Survey $homeUrl for $($homeCase.UserAgent)"
    try {
        $homeBody = Read-HostedBody $homeResponse
        $expectedMarkup = @(
            $homeCase.Stylesheet,
            'https://synthetic.invalid/home-logo.png',
            'https://synthetic.invalid/footer-logo.png',
            'https://synthetic.invalid/metrics/topic.js',
            'https://synthetic.invalid/metrics/s_code.js',
            'https://synthetic.invalid/metrics/pixel.gif'
        )
        $missingMarkup = @($expectedMarkup | Where-Object { !$homeBody.Contains($_) })
        if ([int]$homeResponse.StatusCode -ne 200 -or $missingMarkup.Count) {
            $pageState = if ($homeBody.Contains('Begin Survey')) { 'active survey' }
                         elseif ($homeBody.Contains('Survey has not yet started.')) { 'survey not started' }
                         elseif ($homeBody.Contains('This survey is currently closed.')) { 'survey closed' }
                         else { 'unknown survey state' }
            $pageTitle = [regex]::Match($homeBody, '<title>(.*?)</title>', 'Singleline').Groups[1].Value.Trim()
            throw "Web Survey $homeUrl omitted expected configuration/view markup ($pageState, title: $pageTitle): $($missingMarkup -join ', ')."
        }
    }
    finally { $homeResponse.Dispose() }
    Write-Output "PASS: Web Survey $($homeCase.Application) Home/Index renders $($homeCase.Stylesheet) and configured logo URLs"
}

foreach ($entryCase in $surveyPageCases) {
    $cookies = New-Object Net.CookieContainer
    $homeUrl = "http://localhost:$httpPort/$($entryCase.Application)/Home/$surveyId"
    $homeRequest = New-HostedRequest $homeUrl $entryCase.UserAgent $cookies
    $homeResponse = Get-HostedResponse $homeRequest "Web Survey $($entryCase.Application) survey-entry home"
    try {
        $homeBody = Read-HostedBody $homeResponse
        $passCodeMatch = [regex]::Match($homeBody, '<input[^>]*id="PassCode"[^>]*value="([^"]*)"')
        $responseIdMatch = [regex]::Match($homeBody, '<input[^>]*id="ResponseId"[^>]*value="([^"]*)"')
        if ([int]$homeResponse.StatusCode -ne 200 -or !$passCodeMatch.Success -or !$responseIdMatch.Success) {
            throw "Web Survey $($entryCase.Application) home omitted the synthetic entry credentials."
        }
        $responseId = $responseIdMatch.Groups[1].Value
        $passCode = $passCodeMatch.Groups[1].Value
    }
    finally { $homeResponse.Dispose() }

    $startRequest = New-HostedRequest $homeUrl $entryCase.UserAgent $cookies
    Send-HostedForm $startRequest "PassCode=$([uri]::EscapeDataString($passCode))&ResponseId=$([uri]::EscapeDataString($responseId))"
    $startResponse = Get-HostedResponse $startRequest "Web Survey $($entryCase.Application) survey start"
    try {
        $location = $startResponse.Headers['Location']
        $startBody = Read-HostedBody $startResponse
        $title = [regex]::Match($startBody, '<title>(.*?)</title>', 'Singleline').Groups[1].Value.Trim()
        if ([int]$startResponse.StatusCode -ne 302 -or !$location) {
            throw "Web Survey $($entryCase.Application) survey start returned HTTP $([int]$startResponse.StatusCode) (page title: $title, location: $location)."
        }
        $surveyUri = New-Object Uri ([Uri]$homeUrl), $location
    }
    finally { $startResponse.Dispose() }

    $surveyRequest = New-HostedRequest $surveyUri $entryCase.UserAgent $cookies
    $surveyResponse = Get-HostedResponse $surveyRequest "Web Survey $($entryCase.Application) first survey page"
    try {
        $surveyBody = Read-HostedBody $surveyResponse
        if ([int]$surveyResponse.StatusCode -ne 200 -or
            !$surveyBody.Contains('Synthetic question') -or !$surveyBody.Contains($entryCase.Stylesheet)) {
            throw "Web Survey $($entryCase.Application) first survey page omitted the synthetic question or expected stylesheet."
        }
    }
    finally { $surveyResponse.Dispose() }
    Write-Output "PASS: Web Survey $($entryCase.Application) Home-to-survey entry renders $($entryCase.Stylesheet)"

    $tokenInput = [regex]::Match($surveyBody, '(?is)<input\b[^>]*\bname="__RequestVerificationToken"[^>]*>')
    $tokenValue = [regex]::Match($tokenInput.Value, '(?i)\bvalue="([^"]*)"')
    $answerValue = 'Hosted synthetic answer'
    $postValues = New-Object 'System.Collections.Generic.List[string]'
    $hasToken = $false
    $hasAnswerField = $false
    foreach ($inputMatch in [regex]::Matches($surveyBody, '(?is)<input\b[^>]*>')) {
        $inputTag = $inputMatch.Value
        $nameMatch = [regex]::Match($inputTag, '(?i)\bname="([^"]*)"')
        if (-not $nameMatch.Success) { continue }
        $typeMatch = [regex]::Match($inputTag, '(?i)\btype="([^"]*)"')
        $inputType = if ($typeMatch.Success) { $typeMatch.Groups[1].Value } else { 'text' }
        if ($inputType -in @('button', 'submit', 'image', 'reset')) { continue }
        $valueMatch = [regex]::Match($inputTag, '(?i)\bvalue="([^"]*)"')
        $name = [Net.WebUtility]::HtmlDecode($nameMatch.Groups[1].Value)
        $value = if ($valueMatch.Success) { [Net.WebUtility]::HtmlDecode($valueMatch.Groups[1].Value) } else { '' }
        if ($name -eq '__RequestVerificationToken') { $hasToken = $true }
        if ($name -ieq 'mvcdynamicfield_Question1') {
            $value = $answerValue
            $hasAnswerField = $true
        }
        $postValues.Add("$([uri]::EscapeDataString($name))=$([uri]::EscapeDataString($value))")
    }
    if (-not $hasToken -or -not $tokenValue.Success -or -not $hasAnswerField) {
        throw "Web Survey $($entryCase.Application) first form omitted its antiforgery token or synthetic answer field."
    }
    $postValues.Add('Submitbutton=Submit')
    $postValues.Add('PageNumber=1')

    $entryResponseMatch = [regex]::Match($surveyUri.AbsoluteUri, '(?i)([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})')
    if (-not $entryResponseMatch.Success) {
        throw "Web Survey $($entryCase.Application) first-form URL omitted the synthetic response ID."
    }
    $entryResponseId = [guid]::Parse($entryResponseMatch.Groups[1].Value)
    $answerRequest = New-HostedRequest $surveyUri $entryCase.UserAgent $cookies
    $answerRequest.Referer = $surveyUri.AbsoluteUri
    Send-HostedForm $answerRequest ([string]::Join('&', $postValues))
    $answerResponse = Get-HostedResponse $answerRequest "Web Survey $($entryCase.Application) answer submission"
    try {
        $location = $answerResponse.Headers['Location']
        if ([int]$answerResponse.StatusCode -ne 302 -or !$location -or $location -notmatch '/Final/') {
            throw "Web Survey $($entryCase.Application) answer submission did not redirect to the completion page."
        }
    }
    finally { $answerResponse.Dispose() }

    $connection = New-Object System.Data.SqlClient.SqlConnection $ado
    try {
        $connection.Open()
        $command = $connection.CreateCommand()
        $command.CommandText = @'
SELECT StatusId, ResponseJsonSize, ResponseJson, CONVERT(nvarchar(max), ResponseXML) AS ResponseXml
FROM dbo.SurveyResponse
WHERE ResponseId = @responseId
'@
        [void]$command.Parameters.Add('@responseId', [System.Data.SqlDbType]::UniqueIdentifier)
        $command.Parameters['@responseId'].Value = $entryResponseId
        $reader = $command.ExecuteReader()
        try {
            if (-not $reader.Read()) {
                throw "Web Survey $($entryCase.Application) submitted response was not persisted."
            }
            $responseXml = [string]$reader['ResponseXml']
            $responseJson = if ($reader.IsDBNull($reader.GetOrdinal('ResponseJson'))) { '' } else { [string]$reader['ResponseJson'] }
            if ([int]$reader['StatusId'] -ne 3 -or
                $reader.IsDBNull($reader.GetOrdinal('ResponseJsonSize')) -or
                $responseXml -notlike "*$answerValue*" -or
                $responseJson -notlike "*$answerValue*") {
                throw "Web Survey $($entryCase.Application) submission did not persist the completed status, answer XML, and response JSON."
            }
        }
        finally { $reader.Dispose() }
    }
    finally { $connection.Dispose() }
    Write-Output "PASS: Web Survey $($entryCase.Application) Home-to-survey entry persists a synthetic answer"
}
