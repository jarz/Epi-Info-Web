# HTTP helpers for the hosted Web Survey stages. Dot-source this file.

function New-HostedRequest([uri]$uri, [string]$userAgent, [Net.CookieContainer]$cookies) {
    $request = [Net.HttpWebRequest]::Create($uri)
    $request.Proxy = $null
    $request.AllowAutoRedirect = $false
    $request.Timeout = 30000
    if ($userAgent) { $request.UserAgent = $userAgent }
    if ($cookies) { $request.CookieContainer = $cookies }
    $request
}

function Send-HostedForm([Net.HttpWebRequest]$request, [string]$form) {
    $request.Method = 'POST'
    $request.ContentType = 'application/x-www-form-urlencoded'
    $bytes = [Text.Encoding]::UTF8.GetBytes($form)
    $request.ContentLength = $bytes.Length
    $stream = $request.GetRequestStream()
    try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
}

# HTTP error statuses (4xx/5xx) are rethrown with the page title for diagnosis; other responses, including 302, are returned.
function Get-HostedResponse([Net.HttpWebRequest]$request, [string]$description) {
    try { return $request.GetResponse() }
    catch [Net.WebException] {
        if (-not $_.Exception.Response) { throw }
        $errorResponse = $_.Exception.Response
        try {
            $errorBody = Read-HostedBody $errorResponse
            $title = [regex]::Match($errorBody, '<title>(.*?)</title>', 'Singleline').Groups[1].Value.Trim()
            throw "$description returned HTTP $([int]$errorResponse.StatusCode) (page title: $title)."
        }
        finally { $errorResponse.Dispose() }
    }
}

function Read-HostedBody([Net.WebResponse]$response) {
    $reader = New-Object IO.StreamReader $response.GetResponseStream()
    try { $reader.ReadToEnd() } finally { $reader.Dispose() }
}
