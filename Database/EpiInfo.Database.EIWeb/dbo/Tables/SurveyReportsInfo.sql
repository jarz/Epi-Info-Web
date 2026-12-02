CREATE TABLE [dbo].[SurveyReportsInfo](
    [ReportId] [uniqueidentifier] NOT NULL,
    [SurveyId] [uniqueidentifier] NOT NULL,
    [ReportVersion] [int] NOT NULL,
    [DateCreated] [datetime2](7) NOT NULL,
    [DateEdited] [datetime2](7) NOT NULL,
    [DataSource] [varchar](150) NOT NULL,
    [RecordCount] [int] NOT NULL,
    [ReportName] [varchar](250) NULL,
    [ReportXml] [xml] NULL,
    [ReportDataSize] [int] NULL,
    CONSTRAINT [PK_SurveyReportsInfo] PRIMARY KEY CLUSTERED
    (
        [ReportId] ASC
    )
) ON [PRIMARY] TEXTIMAGE_ON [PRIMARY]
GO

ALTER TABLE [dbo].[SurveyReportsInfo] WITH CHECK ADD CONSTRAINT [FK_SurveyReportsInfo_SurveyMetaData]
FOREIGN KEY([SurveyId]) REFERENCES [dbo].[SurveyMetaData] ([SurveyId])
GO

ALTER TABLE [dbo].[SurveyReportsInfo] CHECK CONSTRAINT [FK_SurveyReportsInfo_SurveyMetaData]
GO
