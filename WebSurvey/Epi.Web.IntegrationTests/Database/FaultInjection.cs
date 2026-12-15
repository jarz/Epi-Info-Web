using System;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests.Database
{
    /// <summary>
    /// A database trigger that makes one kind of publishing write fail, so tests can prove the whole
    /// publication rolls back. The trigger is dropped when the instance is disposed.
    /// </summary>
    internal sealed class FaultTrigger : IDisposable
    {
        private readonly PublishingDatabase db;
        private readonly string name;

        private FaultTrigger(PublishingDatabase db, string name, string createSql)
        {
            this.db = db;
            this.name = name;
            db.Execute(createSql);
        }

        public static FaultTrigger RejectChildWrite(PublishingDatabase db)
        {
            return new FaultTrigger(db, "ProbeRejectRelatedChild", @"
CREATE TRIGGER dbo.ProbeRejectRelatedChild ON dbo.SurveyMetaData
AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted WHERE ViewId = 2 AND SurveyName = 'SyntheticChild')
        THROW 51000, 'Synthetic child write failure', 1;
END;");
        }

        public static FaultTrigger RejectChildDatasource(PublishingDatabase db)
        {
            return new FaultTrigger(db, "ProbeRejectChildDatasource", @"
CREATE TRIGGER dbo.ProbeRejectChildDatasource ON dbo.EIDatasource
AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted d JOIN dbo.SurveyMetaData s ON s.SurveyId = d.SurveyId WHERE s.ViewId = 2)
        THROW 51002, 'Synthetic child datasource failure', 1;
END;");
        }

        public static FaultTrigger RejectParentLink(PublishingDatabase db)
        {
            return new FaultTrigger(db, "ProbeRejectParentLink", @"
CREATE TRIGGER dbo.ProbeRejectParentLink ON dbo.SurveyMetaData
AFTER UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF UPDATE(ParentId) AND EXISTS (SELECT 1 FROM inserted WHERE ViewId = 3 AND SurveyName = 'SyntheticNewChild')
        THROW 51003, 'Synthetic parent link failure', 1;
END;");
        }

        public static FaultTrigger RejectSourceWrite(PublishingDatabase db)
        {
            return new FaultTrigger(db, "ProbeRejectSourceWrite", @"
CREATE TRIGGER dbo.ProbeRejectSourceWrite ON dbo.SourceTables
AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted WHERE SourceTableName = 'SyntheticPublicationSource')
        THROW 51001, 'Synthetic source write failure', 1;
END;");
        }

        public void Dispose()
        {
            db.Execute("IF OBJECT_ID(N'dbo." + name + "', N'TR') IS NOT NULL DROP TRIGGER dbo." + name + ";");
        }
    }

    /// <summary>Adds the optional AllowUpdate column to SourceTables, and drops it again on disposal.</summary>
    internal sealed class AllowUpdateColumn : IDisposable
    {
        private readonly PublishingDatabase db;

        public AllowUpdateColumn(PublishingDatabase db)
        {
            this.db = db;
            db.Execute("ALTER TABLE dbo.SourceTables ADD AllowUpdate bit NULL;");
        }

        public void Dispose()
        {
            db.Execute("IF COL_LENGTH('dbo.SourceTables', 'AllowUpdate') IS NOT NULL ALTER TABLE dbo.SourceTables DROP COLUMN AllowUpdate;");
        }
    }

    /// <summary>
    /// Makes reading the source tables of the given forms fail with a divide-by-zero error by replacing
    /// dbo.SourceTables with a view over the renamed table. While active, snapshots read the renamed table.
    /// </summary>
    internal sealed class SourceReadFailure : IDisposable
    {
        private const string RenamedTable = "dbo.ProbeSourceTables";

        private readonly PublishingDatabase db;
        private bool renamed;
        private bool viewCreated;

        public SourceReadFailure(PublishingDatabase db, params Guid[] failingForms)
        {
            this.db = db;
            try
            {
                foreach (Guid form in failingForms)
                {
                    db.Execute(@"
INSERT dbo.SourceTables (SourceTableName, FormId, SourceTableXml)
VALUES ('SyntheticRejectRead', @form, '<SourceTable TableName=""SyntheticRejectRead""/>');", ("@form", form));
                }
                db.Execute("EXEC sp_rename 'dbo.SourceTables', 'ProbeSourceTables';");
                renamed = true;
                db.Execute(@"
CREATE VIEW dbo.SourceTables AS
SELECT SourceTableName, FormId, SourceTableXml,
       1 / CASE WHEN SourceTableName = 'SyntheticRejectRead' THEN 0 ELSE 1 END AS ProbeRead
FROM dbo.ProbeSourceTables;");
                viewCreated = true;
                db.SourceTable = RenamedTable;
                if (failingForms.Length > 0)
                {
                    var error = Assert.Throws<System.Data.SqlClient.SqlException>(
                        () => db.Rows("SELECT * FROM dbo.SourceTables WHERE FormId = @form;", ("@form", failingForms[0])));
                    Assert.That(error.Number, Is.EqualTo(8134), "Reading the failing form's source tables must raise a divide-by-zero error.");
                }
            }
            catch
            {
                Dispose();
                throw;
            }
        }

        public void Dispose()
        {
            db.SourceTable = "dbo.SourceTables";
            if (viewCreated)
            {
                db.Execute("DROP VIEW dbo.SourceTables;");
                viewCreated = false;
            }
            if (renamed)
            {
                db.Execute("EXEC sp_rename 'dbo.ProbeSourceTables', 'SourceTables';");
                renamed = false;
            }
            db.Execute("DELETE FROM dbo.SourceTables WHERE SourceTableName = 'SyntheticRejectRead';");
        }
    }

    /// <summary>Moves one survey into the foreign synthetic organization and restores its owner on disposal.</summary>
    internal sealed class ForeignOrganizationSurvey : IDisposable
    {
        private readonly PublishingDatabase db;
        private readonly Guid surveyId;
        private readonly object originalOrganizationId;

        public ForeignOrganizationSurvey(PublishingDatabase db, Guid surveyId)
        {
            this.db = db;
            this.surveyId = surveyId;
            originalOrganizationId = db.Rows("SELECT OrganizationId FROM dbo.SurveyMetaData WHERE SurveyId = @surveyId;", ("@surveyId", surveyId))[0][0];
            int rows = db.Execute(@"
UPDATE dbo.SurveyMetaData SET OrganizationId =
    (SELECT OrganizationId FROM dbo.Organization WHERE Organization = 'Synthetic other organization')
WHERE SurveyId = @surveyId;", ("@surveyId", surveyId));
            Assert.That(rows, Is.GreaterThanOrEqualTo(1), "Could not move the survey into the foreign organization.");
        }

        public void Dispose()
        {
            int rows = db.Execute("UPDATE dbo.SurveyMetaData SET OrganizationId = @organizationId WHERE SurveyId = @surveyId;",
                ("@organizationId", originalOrganizationId), ("@surveyId", surveyId));
            Assert.That(rows, Is.GreaterThanOrEqualTo(1), "Could not restore the survey's organization.");
        }
    }
}
