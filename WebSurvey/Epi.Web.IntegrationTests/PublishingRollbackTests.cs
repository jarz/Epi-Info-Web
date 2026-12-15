using System;
using Epi.Web.Common.Message;
using Epi.Web.IntegrationTests.Database;
using Epi.Web.IntegrationTests.Hosting;
using Epi.Web.IntegrationTests.Publishing;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests
{
    /// <summary>
    /// A failure at any step of a related publish or republish must roll the whole publication back, for plain
    /// and SQL-project surveys alike. Each test injects one database fault and compares full table snapshots.
    /// </summary>
    [TestFixture]
    public sealed class PublishingRollbackTests : HostedTestBase
    {
        private const string UpdateFailure = "An error occurred while updating the entries.";
        private const string SourceFailure = "Synthetic source write failure";

        [Test]
        public void FailedChildWrite_RollsBackPublishAndRepublish([Values(1, 2, 3, 4)] int version)
        {
            RelatedHierarchy plain = RelatedHierarchy.Publish(Hosted, version);
            RelatedHierarchy sql = RelatedHierarchy.Publish(Hosted, version, sqlProject: true);
            using (FaultTrigger.RejectChildWrite(Db))
            {
                PublicationSnapshot before = Db.Snapshot();
                RelatedTemplate template = RelatedTemplate.Hierarchy();

                AssertRejected(version, before, Publish(version, template), "child write failure on publish");
                AssertRejected(version, before, Republish(version, plain, template), "child write failure on republish");
                AssertRejected(version, before, Publish(version, template, sqlProject: true), "child write failure on SQL publish");
                AssertRejected(version, before, Republish(version, sql, template, sqlProject: true, failureCatalog: true), "child write failure on SQL republish");
            }
        }

        [Test]
        public void FailedChildDatasourceWrite_RollsBackSqlPublishAndRepublish([Values(1, 2, 3, 4)] int version)
        {
            RelatedHierarchy sql = RelatedHierarchy.Publish(Hosted, version, sqlProject: true);
            using (FaultTrigger.RejectChildDatasource(Db))
            {
                PublicationSnapshot before = Db.Snapshot();
                RelatedTemplate template = RelatedTemplate.Hierarchy();

                AssertRejected(version, before, Publish(version, template, sqlProject: true), "datasource insert failure");
                AssertRejected(version, before, Republish(version, sql, template, sqlProject: true, failureCatalog: true), "datasource update failure");
            }
        }

        [Test]
        public void FailedChildSourceRead_RollsBackRepublish([Values(1, 2, 3, 4)] int version)
        {
            RelatedHierarchy plain = RelatedHierarchy.Publish(Hosted, version);
            RelatedHierarchy sql = RelatedHierarchy.Publish(Hosted, version, sqlProject: true);
            using (new SourceReadFailure(Db, plain.ChildId, sql.ChildId))
            {
                PublicationSnapshot before = Db.Snapshot();
                RelatedTemplate template = RelatedTemplate.Hierarchy();

                AssertRejected(version, before, Republish(version, plain, template), "child source read failure on republish");
                AssertRejected(version, before, Republish(version, sql, template, sqlProject: true, failureCatalog: true), "child source read failure on SQL republish");
            }
        }

        [Test]
        public void FailedParentLink_RollsBackPublishAndRepublish([Values(1, 2, 3, 4)] int version)
        {
            RelatedHierarchy plain = RelatedHierarchy.Publish(Hosted, version);
            RelatedHierarchy sql = RelatedHierarchy.Publish(Hosted, version, sqlProject: true);
            using (FaultTrigger.RejectParentLink(Db))
            {
                PublicationSnapshot before = Db.Snapshot();
                RelatedTemplate expanded = RelatedTemplate.Hierarchy().WithNewChild();

                AssertFaulted(version, before, UpdateFailure, Publish(version, expanded), "parent link failure on publish");
                AssertFaulted(version, before, UpdateFailure, Republish(version, plain, expanded), "parent link failure on republish");
                AssertFaulted(version, before, UpdateFailure, Publish(version, expanded, sqlProject: true), "parent link failure on SQL publish");
                AssertFaulted(version, before, UpdateFailure, Republish(version, sql, expanded, sqlProject: true), "parent link failure on SQL republish");
            }
        }

        [Test]
        public void FailedSourceWrite_RollsBackPublishAndRepublish([Values(1, 2, 3, 4)] int version)
        {
            using (new AllowUpdateColumn(Db))
            {
                RelatedHierarchy plain = RelatedHierarchy.Publish(Hosted, version);
                RelatedHierarchy sql = RelatedHierarchy.Publish(Hosted, version, sqlProject: true);
                Assert.That(Db.Scalar<int>(
                    "SELECT COUNT(*) FROM dbo.SourceTables WHERE FormId IN (@plain, @sql) AND AllowUpdate = 1;",
                    ("@plain", plain.RootId), ("@sql", sql.RootId)), Is.EqualTo(2), "The fixtures must have updatable source tables.");
                using (FaultTrigger.RejectSourceWrite(Db))
                {
                    PublicationSnapshot before = Db.Snapshot();
                    RelatedTemplate template = RelatedTemplate.Hierarchy();

                    AssertFaulted(version, before, SourceFailure, Publish(version, template), "source insert failure");
                    AssertFaulted(version, before, SourceFailure, Republish(version, plain, template), "source update failure");
                    AssertFaulted(version, before, SourceFailure, Publish(version, template, sqlProject: true), "SQL source insert failure");
                    AssertFaulted(version, before, SourceFailure, Republish(version, sql, template, sqlProject: true), "SQL source update failure");
                }
            }
        }

        [Test]
        public void DisabledTransactionEnlistment_IsRejectedWithoutWriting(
            [Values(1, 2, 3, 4)] int version, [Values(Wcf.NoEntityEnlist, Wcf.NoAdoEnlist)] string application)
        {
            RelatedHierarchy hierarchy = RelatedHierarchy.Publish(Hosted, version);
            PublicationSnapshot before = Db.Snapshot();
            ManagerClient manager = Manager(version, application);
            RelatedTemplate template = RelatedTemplate.Hierarchy();
            const string expected = "Related publishing requires transaction enlistment";

            PublishAssert.Faulted(() => manager.Publish(RelatedRequests.Publish(Hosted, version, template)), expected, application + " publish");
            Db.Snapshot().AssertUnchangedFrom(before, "Publish with " + application);
            PublishAssert.Faulted(() => manager.RePublish(RelatedRequests.Republish(Hosted, hierarchy.RootId, version, template)), expected, application + " republish");
            Db.Snapshot().AssertUnchangedFrom(before, "Republish with " + application);
        }

        private Func<PublishResponse> Publish(int version, RelatedTemplate template, bool sqlProject = false)
        {
            ManagerClient manager = Manager(version);
            return () => manager.Publish(RelatedRequests.Publish(Hosted, version, template, sqlProject));
        }

        private Func<PublishResponse> Republish(
            int version, RelatedHierarchy hierarchy, RelatedTemplate template, bool sqlProject = false, bool failureCatalog = false)
        {
            ManagerClient manager = Manager(version);
            return () => manager.RePublish(RelatedRequests.Republish(Hosted, hierarchy.RootId, version, template, sqlProject, failureCatalog));
        }

        private void AssertRejected(int version, PublicationSnapshot before, Func<PublishResponse> call, string because)
        {
            string label = "ManagerService V" + version + " " + because;
            PublishAssert.Rejected(call(), PublishRequests.PublishFailed, label);
            Db.Snapshot().AssertUnchangedFrom(before, label);
        }

        private void AssertFaulted(int version, PublicationSnapshot before, string expectedMessage, Func<PublishResponse> call, string because)
        {
            string label = "ManagerService V" + version + " " + because;
            PublishAssert.Faulted(call, expectedMessage, label);
            Db.Snapshot().AssertUnchangedFrom(before, label);
        }
    }
}
