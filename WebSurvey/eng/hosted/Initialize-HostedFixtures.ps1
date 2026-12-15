# Seeds the synthetic survey, related-form, source-table and report fixtures that the hosted browser stages read.
# Returns the identifiers the browser stages need; the caller reports progress.
function Initialize-HostedFixtures {
    param(
        [Parameter(Mandatory)][System.Data.SqlClient.SqlConnection]$Connection,
        [Parameter(Mandatory)][string]$SurveyId
    )

    $command = $Connection.CreateCommand()
    $command.CommandText = 'SELECT CONVERT(nvarchar(max), TemplateXML) FROM dbo.SurveyMetaData WHERE SurveyId = @surveyId'
    [void]$command.Parameters.AddWithValue('@surveyId', [guid]$SurveyId)
    $template = New-Object System.Xml.XmlDocument
    $template.LoadXml([string]$command.ExecuteScalar())
    $page = $template.SelectSingleNode('/Template/Project/View/Page')
    $dateField = $page.SelectSingleNode('Field[@Name="Question1"]').CloneNode($true)
    $dateField.SetAttribute('Name', 'DateQuestion')
    $dateField.SetAttribute('PromptText', 'Synthetic date question')
    $dateField.SetAttribute('Position', '0')
    $dateField.SetAttribute('TabIndex', '1')
    $dateField.SetAttribute('FieldTypeId', '7')
    $dateField.SetAttribute('UniqueId', [guid]::NewGuid().ToString())
    $dateField.SetAttribute('FieldId', '5')
    $dateField.SetAttribute('PromptLeftPositionPercentage', '0.4')
    $dateField.SetAttribute('PromptTopPositionPercentage', '0.2')
    $dateField.SetAttribute('ControlLeftPositionPercentage', '0.4')
    $dateField.SetAttribute('ControlTopPositionPercentage', '0.22')
    [void]$page.AppendChild($dateField)
    $command = $Connection.CreateCommand()
    $command.CommandText = 'UPDATE dbo.SurveyMetaData SET TemplateXML = @template WHERE SurveyId = @surveyId'
    $templateParameter = $command.Parameters.Add('@template', [System.Data.SqlDbType]::Xml)
    $templateParameter.Value = $template.OuterXml
    [void]$command.Parameters.AddWithValue('@surveyId', [guid]$SurveyId)
    [void]$command.ExecuteNonQuery()

    $relatedRootId = [guid]::NewGuid()
    $relatedChildId = [guid]::NewGuid()
    $relatedTemplate = $template.Clone()
    $relatedPage = $relatedTemplate.SelectSingleNode('/Template/Project/View/Page')
    $relatedButton = $relatedPage.SelectSingleNode('Field[@Name="Question1"]').CloneNode($true)
    $relatedButton.SetAttribute('Name', 'ChildRecords')
    $relatedButton.SetAttribute('PromptText', 'Child records')
    $relatedButton.SetAttribute('FieldTypeId', '20')
    $relatedButton.SetAttribute('RelatedViewId', '2')
    $relatedButton.SetAttribute('FieldId', '6')
    $relatedButton.SetAttribute('TabIndex', '2')
    $relatedButton.SetAttribute('UniqueId', [guid]::NewGuid().ToString())
    [void]$relatedPage.AppendChild($relatedButton)
    $clickButton = $relatedButton.CloneNode($true)
    $clickButton.SetAttribute('Name', 'ChildRecordsWithClick')
    $clickButton.SetAttribute('PromptText', 'Child records with click code')
    $clickButton.SetAttribute('FieldId', '7')
    $clickButton.SetAttribute('TabIndex', '3')
    $clickButton.SetAttribute('UniqueId', [guid]::NewGuid().ToString())
    [void]$relatedPage.AppendChild($clickButton)
    $relatedTemplate.SelectSingleNode('/Template/Project/View').SetAttribute(
        'CheckCode', "Field ChildRecordsWithClick`n Click`n ASSIGN Question1 = `"Click check code ran`"`n End-Click`nEnd-Field")

    $childTemplate = $template.Clone()
    $childView = $childTemplate.SelectSingleNode('/Template/Project/View')
    $childView.SetAttribute('Name', 'SyntheticChild')
    $childView.SetAttribute('ViewId', '2')
    $childView.SetAttribute('IsRelatedView', 'True')
    $childPage = $childView.SelectSingleNode('Page')
    $childPage.SetAttribute('ViewId', '2')
    $childPage.SetAttribute('Name', 'Synthetic child page')
    $childDate = $childPage.SelectSingleNode('Field[@Name="DateQuestion"]')
    [void]$childPage.RemoveChild($childDate)
    $childQuestion = $childPage.SelectSingleNode('Field[@Name="Question1"]')
    $childQuestion.SetAttribute('Name', 'ChildQuestion')
    $childQuestion.SetAttribute('PromptText', 'Synthetic child question')
    $childQuestion.SetAttribute('PageName', 'Synthetic child page')
    $childQuestion.SetAttribute('UniqueId', [guid]::NewGuid().ToString())

    foreach ($relatedForm in @(
        @{ Id = $relatedRootId; Name = 'Synthetic related parent'; ViewId = 1; ParentId = [DBNull]::Value; Xml = $relatedTemplate.OuterXml },
        @{ Id = $relatedChildId; Name = 'Synthetic related child'; ViewId = 2; ParentId = $relatedRootId; Xml = $childTemplate.OuterXml }
    )) {
        $command = $Connection.CreateCommand()
        $command.CommandText = @'
INSERT dbo.SurveyMetaData
    (SurveyId, SurveyTypeId, StartDate, ClosingDate, SurveyName, TemplateXML, UserPublishKey, TemplateXMLSize, OrganizationId, ParentId, ViewId)
SELECT @id, SurveyTypeId, StartDate, ClosingDate, @name, @template, UserPublishKey, DATALENGTH(@template), OrganizationId, @parentId, @viewId
FROM dbo.SurveyMetaData WHERE SurveyId = @sourceId;
'@
        [void]$command.Parameters.AddWithValue('@id', $relatedForm.Id)
        [void]$command.Parameters.AddWithValue('@name', $relatedForm.Name)
        $templateParameter = $command.Parameters.Add('@template', [System.Data.SqlDbType]::Xml)
        $templateParameter.Value = $relatedForm.Xml
        $parentParameter = $command.Parameters.Add('@parentId', [System.Data.SqlDbType]::UniqueIdentifier)
        $parentParameter.Value = $relatedForm.ParentId
        [void]$command.Parameters.AddWithValue('@viewId', $relatedForm.ViewId)
        [void]$command.Parameters.AddWithValue('@sourceId', [guid]$SurveyId)
        if ($command.ExecuteNonQuery() -lt 1) { throw "Failed to seed $($relatedForm.Name)." }
    }

    $command = $Connection.CreateCommand()
    $command.CommandText = @'
INSERT dbo.SourceTables (SourceTableName, FormId, SourceTableXml)
VALUES (@name, @survey,
    '<SourceTable TableName="SyntheticAutocomplete"><Item SyntheticAutocomplete="one"/><Item SyntheticAutocomplete="o&amp;nly"/><Item SyntheticAutocomplete="other"/></SourceTable>');
'@
    [void]$command.Parameters.AddWithValue('@name', 'SyntheticAutocomplete')
    [void]$command.Parameters.AddWithValue('@survey', [guid]$SurveyId)
    [void]$command.ExecuteNonQuery()

    $reportId = [guid]::NewGuid()
    $command = $Connection.CreateCommand()
    $command.CommandText = @'
INSERT dbo.Admin (AdminId, AdminEmail, OrganizationId, IsActive, Notify)
SELECT NEWID(), 'synthetic-manager@example.test', OrganizationId, 1, 0
FROM dbo.SurveyMetaData WHERE SurveyId = @surveyId;
INSERT dbo.SurveyReportsInfo
    (ReportId, SurveyId, ReportVersion, DateCreated, DateEdited, DataSource, RecordCount, ReportName, ReportXml, ReportDataSize)
VALUES
    (@reportId, @surveyId, 1, SYSUTCDATETIME(), SYSUTCDATETIME(), 'Synthetic hosted source', 1, 'Synthetic hosted report', '<Report />', 0);
INSERT dbo.SurveyReports
    (ReportId, GadgetId, GadgetNumber, GadgetVersion, ReportHtml, DateCreated, DateEdited)
VALUES
    (@reportId, NEWID(), 0, 1, @gadgetHtml, SYSUTCDATETIME(), SYSUTCDATETIME());
'@
    [void]$command.Parameters.AddWithValue('@reportId', $reportId)
    [void]$command.Parameters.AddWithValue('@surveyId', [guid]$SurveyId)
    [void]$command.Parameters.AddWithValue('@gadgetHtml', @'
<section id="synthetic-report-fixture">Synthetic hosted report fixture</section>
<div class="zoom border rounded bg-light text-dark GadgetDiv">
  <h2 class="gadgetHeading">Synthetic chart</h2>
  <div id="piechart0"></div>
  <script>
    var piechart0 = c3.generate({
      bindto: '#piechart0',
      data: { columns: [['Synthetic A', 2], ['Synthetic B', 3]], type: 'pie' },
      color: { pattern: ['#ff0000', '#0000ff'] },
      legend: { show: true, position: top },
      size: { width: 400, height: 300 },
      label: { format: function(value, ratio, id) { return d3.format('$')(value); } }
    });
  </script>
</div>
<div class="zoom border rounded bg-light text-dark GadgetDiv">
  <h2 class="gadgetHeading">Synthetic word cloud</h2>
  <canvas id="synthetic-wordcloud" width="400" height="200"></canvas>
  <script>
    var syntheticWordcloud = document.getElementById('synthetic-wordcloud');
    window.syntheticWordcloudDrawn = 0;
    window.syntheticWordcloudStopped = false;
    syntheticWordcloud.addEventListener('wordclouddrawn', function(event) {
      if (event.detail.drawn) window.syntheticWordcloudDrawn++;
    });
    syntheticWordcloud.addEventListener('wordcloudstop', function() {
      window.syntheticWordcloudStopped = true;
    });
    WordCloud(syntheticWordcloud, {
      list: [['Synthetic', 2], ['Report', 1]],
      color: '#123456',
      rotateRatio: 0,
      shuffle: false
    });
  </script>
</div>
'@)
    [void]$command.ExecuteNonQuery()

    return [pscustomobject]@{ ReportId = $reportId; RelatedRootId = $relatedRootId; RelatedChildId = $relatedChildId }
}
