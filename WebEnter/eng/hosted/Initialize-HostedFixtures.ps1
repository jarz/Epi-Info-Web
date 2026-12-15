$passwordSalt = [Epi.Web.Enter.Common.Security.PasswordSalt]::Generate()
$config.SelectSingleNode("/configuration/appSettings/add[@key='KeyForUserPasswordSalt']").SetAttribute('value', $passwordSalt)
$syntheticUser = 'login-probe@example.test'
$syntheticPassword = [guid]::NewGuid().ToString('N')
$hasher = New-Object Epi.Web.Enter.Common.Security.PasswordHasher $passwordSalt
$passwordHash = $hasher.HashPassword($hasher.CreateSalt($syntheticUser), $syntheticPassword)
$connection = New-Object System.Data.SqlClient.SqlConnection $ado
try {
    $connection.Open()
    $command = $connection.CreateCommand()
    $command.CommandText = @'
INSERT dbo.Role (RoleValue, RoleDescription) VALUES (1, 'Synthetic base role');
INSERT dbo.Role (RoleValue, RoleDescription) VALUES (2, 'Synthetic login role');
DECLARE @role int = SCOPE_IDENTITY();
-- Web Enter writes RecordSourceId 1 and Web Survey writes 2; the shared database fixture seeds only 3 and 4.
INSERT dbo.lk_RecordSource (RecordSourceId, RecordSource)
SELECT source.Id, source.Name
FROM (VALUES (1, 'WebEnter'), (2, 'WebSurvey')) source (Id, Name)
WHERE NOT EXISTS (SELECT 1 FROM dbo.lk_RecordSource existing WHERE existing.RecordSourceId = source.Id);
INSERT dbo.[User] (UserName, FirstName, LastName, PasswordHash, ResetPassword, EmailAddress, PhoneNumber, UGuid)
VALUES (@name, 'Synthetic', 'Login', @hash, 0, @name, '', NEWID());
DECLARE @user int = SCOPE_IDENTITY();
UPDATE dbo.SurveyMetaData
SET OwnerId = @user, IsSQLProject = 0, IsShareable = 0, DataAccessRuleId = 1, ViewId = 1
WHERE SurveyId = @survey;
-- Publishing always sets these flags, and the EF mapper casts them to bool. Web Enter reads an arbitrary
-- SurveyMetaData row when a request omits SurveyId (child redirects do), so every seeded form must be realistic.
UPDATE dbo.SurveyMetaData
SET IsSQLProject = COALESCE(IsSQLProject, 0), IsShareable = COALESCE(IsShareable, 0)
WHERE IsSQLProject IS NULL OR IsShareable IS NULL;
INSERT dbo.ResponseDisplaySettings (FormId, ColumnName, SortOrder)
VALUES (@survey, 'Question1', 1);
INSERT dbo.UserOrganization (UserID, OrganizationID, RoleId, Active)
SELECT @user, OrganizationId, @role, 1 FROM dbo.SurveyMetaData WHERE SurveyId = @survey;
INSERT dbo.SurveyResponseUser (UserId, ResponseId)
SELECT @user, response.ResponseId
FROM dbo.SurveyResponse response
WHERE response.SurveyId = @survey
  AND NOT EXISTS (
      SELECT 1 FROM dbo.SurveyResponseUser link
      WHERE link.UserId = @user AND link.ResponseId = response.ResponseId
  );
'@
    [void]$command.Parameters.AddWithValue('@name', $syntheticUser)
    [void]$command.Parameters.AddWithValue('@hash', $passwordHash)
    [void]$command.Parameters.AddWithValue('@survey', [guid]$surveyId)
    [void]$command.ExecuteNonQuery()
}
finally { $connection.Dispose() }
$connection = New-Object System.Data.SqlClient.SqlConnection $ado
try {
    $connection.Open()
    $command = $connection.CreateCommand()
    $command.CommandText = 'SELECT CONVERT(nvarchar(max), TemplateXML) FROM dbo.SurveyMetaData WHERE SurveyId = @surveyId'
    [void]$command.Parameters.AddWithValue('@surveyId', [guid]$surveyId)
    $templateXml = [string]$command.ExecuteScalar()
    $template = New-Object System.Xml.XmlDocument
    $template.LoadXml($templateXml)
    $page = $template.SelectSingleNode('/Template/Project/View/Page')
    $dateField = $page.SelectSingleNode('Field[@Name="Question1"]').CloneNode($true)
    $dateField.SetAttribute('Name', 'DateQuestion')
    $dateField.SetAttribute('PromptText', 'Synthetic date question')
    # Position is the zero-based page index, not the on-page order.
    $dateField.SetAttribute('Position', '0')
    $dateField.SetAttribute('TabIndex', '1')
    $dateField.SetAttribute('FieldTypeId', '7')
    $dateField.SetAttribute('UniqueId', [guid]::NewGuid().ToString())
    $dateField.SetAttribute('FieldId', '5')
    $dateField.SetAttribute('PromptLeftPositionPercentage', '0.1640625')
    $dateField.SetAttribute('PromptTopPositionPercentage', '0.14')
    $dateField.SetAttribute('ControlLeftPositionPercentage', '0.1640625')
    $dateField.SetAttribute('ControlTopPositionPercentage', '0.16')
    [void]$page.AppendChild($dateField)
    $relatedButton = $page.SelectSingleNode('Field[@Name="Question1"]').CloneNode($true)
    $relatedButton.SetAttribute('Name', 'ChildRecords')
    $relatedButton.SetAttribute('PromptText', 'Child records')
    $relatedButton.SetAttribute('FieldTypeId', '20')
    $relatedButton.SetAttribute('RelatedViewId', '2')
    $relatedButton.SetAttribute('FieldId', '6')
    $relatedButton.SetAttribute('TabIndex', '2')
    $relatedButton.SetAttribute('UniqueId', [guid]::NewGuid().ToString())
    [void]$page.AppendChild($relatedButton)
    $command = $connection.CreateCommand()
    $command.CommandText = 'UPDATE dbo.SurveyMetaData SET TemplateXML = @template WHERE SurveyId = @surveyId'
    $templateParameter = $command.Parameters.Add('@template', [System.Data.SqlDbType]::Xml)
    $templateParameter.Value = $template.OuterXml
    [void]$command.Parameters.AddWithValue('@surveyId', [guid]$surveyId)
    [void]$command.ExecuteNonQuery()

    $relatedChildId = [guid]::NewGuid()
    $childTemplate = $template.Clone()
    $childView = $childTemplate.SelectSingleNode('/Template/Project/View')
    $childView.SetAttribute('Name', 'SyntheticChild')
    $childView.SetAttribute('ViewId', '2')
    $childView.SetAttribute('IsRelatedView', 'True')
    $childPage = $childView.SelectSingleNode('Page')
    $childPage.SetAttribute('ViewId', '2')
    $childPage.SetAttribute('Name', 'Synthetic child page')
    foreach ($fieldName in 'DateQuestion', 'ChildRecords') {
        $field = $childPage.SelectSingleNode("Field[@Name='$fieldName']")
        if ($field) { [void]$childPage.RemoveChild($field) }
    }
    $childQuestion = $childPage.SelectSingleNode('Field[@Name="Question1"]')
    $childQuestion.SetAttribute('Name', 'ChildQuestion')
    $childQuestion.SetAttribute('PromptText', 'Synthetic child question')
    $childQuestion.SetAttribute('PageName', 'Synthetic child page')
    $childQuestion.SetAttribute('UniqueId', [guid]::NewGuid().ToString())
    $command = $connection.CreateCommand()
    $command.CommandText = @'
INSERT dbo.SurveyMetaData
    (SurveyId, SurveyTypeId, StartDate, ClosingDate, SurveyName, TemplateXML, UserPublishKey, TemplateXMLSize, OrganizationId, ParentId, ViewId,
     OwnerId, IsSQLProject, IsShareable, DataAccessRuleId)
SELECT @childId, SurveyTypeId, StartDate, ClosingDate, 'Synthetic related child', @template, UserPublishKey, DATALENGTH(@template), OrganizationId, @parentId, 2,
     OwnerId, COALESCE(IsSQLProject, 0), COALESCE(IsShareable, 0), COALESCE(DataAccessRuleId, 1)
FROM dbo.SurveyMetaData WHERE SurveyId = @parentId;
'@
    [void]$command.Parameters.AddWithValue('@childId', $relatedChildId)
    $childTemplateParameter = $command.Parameters.Add('@template', [System.Data.SqlDbType]::Xml)
    $childTemplateParameter.Value = $childTemplate.OuterXml
    [void]$command.Parameters.AddWithValue('@parentId', [guid]$surveyId)
    if ($command.ExecuteNonQuery() -lt 1) { throw 'Failed to seed the synthetic related child survey.' }

    $reportId = [guid]::NewGuid()
    $command = $connection.CreateCommand()
    $command.CommandText = @'
INSERT dbo.SurveyReportsInfo
    (ReportId, SurveyId, ReportVersion, DateCreated, DateEdited, DataSource, RecordCount, ReportName, ReportXml, ReportDataSize)
VALUES
    (@reportId, @surveyId, 1, SYSUTCDATETIME(), SYSUTCDATETIME(), 'Synthetic hosted source', 1, 'Synthetic hosted report', '<Report />', 0);
INSERT dbo.SurveyReports
    (ReportId, GadgetId, GadgetNumber, GadgetVersion, ReportHtml, DateCreated, DateEdited)
VALUES
    (@reportId, NEWID(), 0, 1, '<section id="synthetic-report-fixture">Synthetic hosted Report fixture</section>', SYSUTCDATETIME(), SYSUTCDATETIME());
'@
    [void]$command.Parameters.AddWithValue('@reportId', $reportId)
    [void]$command.Parameters.AddWithValue('@surveyId', [guid]$surveyId)
    [void]$command.ExecuteNonQuery()
    Write-Output 'PASS: seeded Web Enter browser fixtures for mobile date and Report pages'
}
finally { $connection.Dispose() }
