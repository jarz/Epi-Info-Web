using System;
using System.Collections.Generic;
using Epi.Web.Common.DTO;
using Epi.Web.Common.Message;
using Epi.Web.IntegrationTests.Database;
using Epi.Web.IntegrationTests.Hosting;
using Epi.Web.IntegrationTests.Publishing;
using Epi.Web.WCF.SurveyService;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests
{
    /// <summary>Source-table updates are honoured only where the schema and the table's AllowUpdate flag permit them.</summary>
    [TestFixture]
    public sealed class SourceTableUpdateTests : HostedTestBase
    {
        private const string SourceItemSql = @"
SELECT COUNT(*) FROM dbo.SourceTables
WHERE FormId = @rootId AND SourceTableName = 'SyntheticPublicationSource'
  AND SourceTableXml.exist('/SourceTable/Item[@SyntheticPublicationSource=sql:variable(""@expected"")]') = 1";

        [Test]
        public void Republish_WithoutUpdatePermissionColumn_LeavesSourceTableUnchanged()
        {
            RelatedHierarchy hierarchy = RelatedHierarchy.Publish(Hosted);

            PublishResponse response = Manager(1).RePublish(RelatedRequests.Republish(
                Hosted, hierarchy.RootId, 1, RelatedTemplate.Hierarchy().WithSourceItem("changed")));

            PublishAssert.Republished(response, hierarchy.RootId, "Republish with the legacy source-table schema");
            Assert.That(SourceItemCount(hierarchy.RootId, "synthetic"), Is.EqualTo(1), "A legacy source table must not be updated by republish.");
        }

        [Test]
        public void DirectUpdate_WithoutUpdatePermissionColumn_IsRejectedUnchanged([Values(false, true)] bool updateStatus)
        {
            RelatedHierarchy hierarchy = RelatedHierarchy.Publish(Hosted);
            var request = new SourceTablesRequest
            {
                SurveyId = hierarchy.RootId.ToString("D"),
                List = new List<SourceTableDTO>
                {
                    new SourceTableDTO
                    {
                        TableName = RelatedTemplate.SourceTableName,
                        TableXml = "<SourceTable TableName=\"SyntheticPublicationSource\" />",
                        AllowUpdate = true,
                        UpdateStatus = updateStatus
                    }
                }
            };

            bool updated = Wcf.Invoke<IDataService, bool>(
                Hosted.RootAddress("SurveyDataService.svc"), Hosted.SharedKey, service => service.UpdateSourceTable(request));

            Assert.That(updated, Is.False, "A legacy source table update must report that permissions are unsupported.");
            Assert.That(SourceItemCount(hierarchy.RootId, "synthetic"), Is.EqualTo(1), "The rejected update must leave the source table unchanged.");
        }

        [Test]
        public void Republish_WithAllowUpdateEnabled_UpdatesSourceTable()
        {
            using (new AllowUpdateColumn(Db))
            {
                RelatedHierarchy hierarchy = RelatedHierarchy.Publish(Hosted);
                Db.Execute(@"
UPDATE dbo.SourceTables SET SourceTableXml = '<SourceTable TableName=""SyntheticPublicationSource""><Item SyntheticPublicationSource=""before""/></SourceTable>'
WHERE FormId = @rootId AND SourceTableName = 'SyntheticPublicationSource' AND AllowUpdate = 1;",
                    ("@rootId", hierarchy.RootId));
                Assert.That(SourceItemCount(hierarchy.RootId, "before"), Is.EqualTo(1), "The fixture source table was not prepared.");

                PublishResponse response = Manager(1).RePublish(RelatedRequests.Republish(
                    Hosted, hierarchy.RootId, 1, RelatedTemplate.Hierarchy()));

                PublishAssert.Republished(response, hierarchy.RootId, "Republish with updates enabled");
                Assert.That(SourceItemCount(hierarchy.RootId, "synthetic"), Is.EqualTo(1), "An updatable source table must follow the republished template.");
            }
        }

        [Test]
        public void Republish_WithAllowUpdateDisabled_LeavesSourceTableUnchanged()
        {
            using (new AllowUpdateColumn(Db))
            {
                RelatedHierarchy hierarchy = RelatedHierarchy.Publish(Hosted);
                int disabled = Db.Execute(@"
UPDATE dbo.SourceTables SET AllowUpdate = 0
WHERE FormId = @rootId AND SourceTableName = 'SyntheticPublicationSource';", ("@rootId", hierarchy.RootId));
                Assert.That(disabled, Is.EqualTo(1));

                PublishResponse response = Manager(1).RePublish(RelatedRequests.Republish(
                    Hosted, hierarchy.RootId, 1, RelatedTemplate.Hierarchy().WithSourceItem("changed")));

                PublishAssert.Republished(response, hierarchy.RootId, "Republish with updates disabled");
                Assert.That(SourceItemCount(hierarchy.RootId, "synthetic"), Is.EqualTo(1), "A read-only source table must not change on republish.");
                Assert.That(Db.Scalar<int>(
                    "SELECT COUNT(*) FROM dbo.SourceTables WHERE FormId = @rootId AND SourceTableName = 'SyntheticPublicationSource' AND AllowUpdate = 0;",
                    ("@rootId", hierarchy.RootId)), Is.EqualTo(1));
            }
        }

        private int SourceItemCount(Guid rootId, string expected)
        {
            return Db.Scalar<int>(SourceItemSql, ("@rootId", rootId), ("@expected", expected));
        }
    }
}
