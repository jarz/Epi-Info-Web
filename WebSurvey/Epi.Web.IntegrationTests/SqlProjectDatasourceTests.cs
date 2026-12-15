using System;
using Epi.Web.Common.Message;
using Epi.Web.IntegrationTests.Publishing;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests
{
    /// <summary>SQL-project publishing keeps exactly one datasource per survey, including across republishes.</summary>
    [TestFixture]
    public sealed class SqlProjectDatasourceTests : HostedTestBase
    {
        private const string DatasourceCountSql = @"
SELECT COUNT(*) FROM dbo.EIDatasource
WHERE SurveyId IN (@rootId, @childId) AND InitialCatalog = @catalog AND DatasourceServerName = 'synthetic.invalid';";

        [Test]
        public void PublishAndRepublish_KeepOneDatasourcePerRelatedSurvey([Values(1, 2, 3, 4)] int version)
        {
            RelatedHierarchy hierarchy = RelatedHierarchy.Publish(Hosted, version, sqlProject: true);

            Assert.That(DatasourceCount(hierarchy, "SyntheticPublished"), Is.EqualTo(2), "Publish must create one datasource per survey.");

            PublishResponse response = Manager(version).RePublish(
                RelatedRequests.Republish(Hosted, hierarchy.RootId, version, RelatedTemplate.Hierarchy(), sqlProject: true));

            PublishAssert.Republished(response, hierarchy.RootId, "SQL-project related republish");
            Assert.That(DatasourceCount(hierarchy, "SyntheticRepublished"), Is.EqualTo(2), "Republish must update both datasources.");
            Assert.That(TotalDatasources(hierarchy), Is.EqualTo(2), "Republish must not duplicate datasources.");
        }

        [Test]
        public void Republish_UpdatesExistingLegacyDuplicateDatasources()
        {
            RelatedHierarchy hierarchy = RelatedHierarchy.Publish(Hosted, 1, sqlProject: true);
            int duplicated = Db.Execute(@"
INSERT dbo.EIDatasource (DatasourceServerName, DatabaseType, InitialCatalog, PersistSecurityInfo, SurveyId, DatabaseUserID, Password)
SELECT DatasourceServerName, DatabaseType, 'SyntheticLegacy', PersistSecurityInfo, SurveyId, DatabaseUserID, Password
FROM dbo.EIDatasource WHERE SurveyId IN (@rootId, @childId);",
                ("@rootId", hierarchy.RootId), ("@childId", hierarchy.ChildId));
            Assert.That(duplicated, Is.EqualTo(2), "Could not seed legacy duplicate datasources.");

            PublishResponse response = Manager(1).RePublish(
                RelatedRequests.Republish(Hosted, hierarchy.RootId, 1, RelatedTemplate.Hierarchy(), sqlProject: true));

            PublishAssert.Republished(response, hierarchy.RootId, "SQL-project republish with duplicate datasources");
            Assert.That(DatasourceCount(hierarchy, "SyntheticRepublished"), Is.EqualTo(4), "Every existing datasource row must be updated.");
        }

        private int DatasourceCount(RelatedHierarchy hierarchy, string catalog)
        {
            return Db.Scalar<int>(DatasourceCountSql,
                ("@rootId", hierarchy.RootId), ("@childId", hierarchy.ChildId), ("@catalog", catalog));
        }

        private int TotalDatasources(RelatedHierarchy hierarchy)
        {
            return Db.Scalar<int>("SELECT COUNT(*) FROM dbo.EIDatasource WHERE SurveyId IN (@rootId, @childId);",
                ("@rootId", hierarchy.RootId), ("@childId", hierarchy.ChildId));
        }
    }
}
