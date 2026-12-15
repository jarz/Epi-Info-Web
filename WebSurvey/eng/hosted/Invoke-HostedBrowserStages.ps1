# Browser stages of the hosted Web Survey run: Android and desktop Playwright probes, persisted-answer
# checks and the manager report/export probe. Dot-sourced by Invoke-WebHostedWcfProbe.ps1, which supplies
# $httpPort, $surveyId, $relatedRootId, $relatedChildId, $reportId, $managerKey, $ado, $nodeCommand,
# $browserProbe, $desktopBrowserProbe, $managerBrowserProbe and $DesktopBrowserEngines.

& $nodeCommand.Source $browserProbe "http://localhost:$httpPort" $surveyId $relatedRootId.ToString()
$browserExitCode = $LASTEXITCODE
if ($browserExitCode -ne 0) {
    throw "Web Survey Android mobile-browser probe failed ($browserExitCode)."
}

foreach ($browserEngine in $DesktopBrowserEngines) {
    [Environment]::SetEnvironmentVariable('BROWSER_ENGINE', $browserEngine, 'Process')
    $desktopBrowserOutput = & {
        # Windows PowerShell turns redirected stderr into a terminating error under Stop, discarding the probe's diagnostics.
        $ErrorActionPreference = 'Continue'
        & $nodeCommand.Source $desktopBrowserProbe "http://localhost:$httpPort" $surveyId 2>&1 | ForEach-Object { "$_" }
    }
    $desktopBrowserExitCode = $LASTEXITCODE
    $desktopBrowserOutput | ForEach-Object { Write-Output $_ }
    if ($desktopBrowserExitCode -ne 0) {
        throw "Web Survey desktop $browserEngine browser probe failed ($desktopBrowserExitCode)."
    }
}

$connection = New-Object System.Data.SqlClient.SqlConnection $ado
try {
    $connection.Open()
    foreach ($browserEngine in $DesktopBrowserEngines) {
        $command = $connection.CreateCommand()
        $command.CommandText = @'
SELECT COUNT(*)
FROM dbo.SurveyResponse
WHERE SurveyId = @surveyId AND StatusId = 3
  AND CONVERT(nvarchar(max), ResponseXML) LIKE @answer
'@
        [void]$command.Parameters.AddWithValue('@surveyId', [guid]$surveyId)
        [void]$command.Parameters.AddWithValue('@answer', "%Desktop $browserEngine synthetic answer%")
        if ([int]$command.ExecuteScalar() -ne 2) {
            throw "Desktop $browserEngine browser submissions were not persisted in both service modes."
        }
        Write-Output "PASS: Web Survey desktop $browserEngine submissions persist in both service modes"
    }

    foreach ($application in 'mvc', 'integrated') {
        $command = $connection.CreateCommand()
        $command.CommandText = @'
SELECT COUNT(*)
FROM dbo.SurveyResponse child
JOIN dbo.SurveyResponse parent ON child.RelateParentId = parent.ResponseId
WHERE child.SurveyId = @childId AND parent.SurveyId = @parentId
  AND CONVERT(nvarchar(max), child.ResponseXML) LIKE @childAnswer
  AND CONVERT(nvarchar(max), parent.ResponseXML) LIKE @parentAnswer
  AND EXISTS (
    SELECT 1 FROM dbo.SurveyResponse sibling
    WHERE sibling.SurveyId = @childId AND sibling.RelateParentId = parent.ResponseId
      AND sibling.ResponseId <> child.ResponseId
      AND CONVERT(nvarchar(max), sibling.ResponseXML) LIKE @secondChildAnswer
  )
'@
        [void]$command.Parameters.AddWithValue('@childId', $relatedChildId)
        [void]$command.Parameters.AddWithValue('@parentId', $relatedRootId)
        [void]$command.Parameters.AddWithValue('@childAnswer', "%Synthetic $application child answer%")
        [void]$command.Parameters.AddWithValue('@secondChildAnswer', "%Synthetic $application second child answer%")
        [void]$command.Parameters.AddWithValue('@parentAnswer', "%Synthetic $application parent answer%")
        if ([int]$command.ExecuteScalar() -ne 1) {
            throw "Web Survey $application did not persist the expected linked parent and child answers."
        }
        Write-Output "PASS: Web Survey $application persists a parent and two linked child answers"
    }
}
finally { $connection.Dispose() }

foreach ($browserEngine in $DesktopBrowserEngines) {
    [Environment]::SetEnvironmentVariable('BROWSER_ENGINE', $browserEngine, 'Process')
    $managerBrowserOutput = & {
        $ErrorActionPreference = 'Continue'
        $managerKey | & $nodeCommand.Source $managerBrowserProbe "http://localhost:$httpPort" $surveyId $reportId 2>&1 | ForEach-Object { "$_" }
    }
    $managerBrowserExitCode = $LASTEXITCODE
    $managerBrowserOutput | ForEach-Object { Write-Output $_ }
    if ($managerBrowserExitCode -ne 0) {
        throw "Web Survey hosted manager report/export probe failed in $browserEngine ($managerBrowserExitCode)."
    }
}
