CREATE TABLE [dbo].[SurveyReports](
    [ReportId] [uniqueidentifier] NOT NULL,
    [GadgetId] [uniqueidentifier] NOT NULL,
    [GadgetNumber] [int] NOT NULL,
    [GadgetVersion] [int] NOT NULL,
    [ReportHtml] [text] NOT NULL,
    [DateCreated] [datetime2](7) NOT NULL,
    [DateEdited] [datetime2](7) NOT NULL,
    CONSTRAINT [PK_SurveyReports] PRIMARY KEY CLUSTERED
    (
        [ReportId] ASC,
        [GadgetId] ASC
    )
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO

ALTER TABLE [dbo].[SurveyReports] WITH CHECK ADD CONSTRAINT [FK_SurveyReports_SurveyReportsInfo]
FOREIGN KEY([ReportId]) REFERENCES [dbo].[SurveyReportsInfo] ([ReportId])
GO

ALTER TABLE [dbo].[SurveyReports] CHECK CONSTRAINT [FK_SurveyReports_SurveyReportsInfo]
GO
