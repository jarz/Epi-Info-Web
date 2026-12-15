using Epi.Web.Common.Message;
using Epi.Web.IntegrationTests.Database;
using Epi.Web.IntegrationTests.Publishing;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests
{
    /// <summary>Rejected related-survey republishes must leave the existing hierarchy and its responses untouched.</summary>
    [TestFixture]
    public sealed class RelatedRepublishValidationTests : HostedTestBase
    {
        [Test]
        public void Republish_WithInvalidTemplate_IsRejectedUnchanged(
            [Values(1, 2, 3, 4)] int version,
            [Values(InvalidRelatedTemplate.MissingChildName, InvalidRelatedTemplate.MissingRelatedView,
                    InvalidRelatedTemplate.DuplicateView, InvalidRelatedTemplate.MissingFieldType,
                    InvalidRelatedTemplate.ViewIdZero, InvalidRelatedTemplate.ViewIdNegative)] InvalidRelatedTemplate template)
        {
            RelatedHierarchy hierarchy = RelatedHierarchy.Publish(Hosted);
            SingleViewSurveys.InsertResponse(Db, hierarchy.RootId);
            PublicationSnapshot before = Db.Snapshot();

            PublishResponse response = Manager(version).RePublish(
                RelatedRequests.Republish(Hosted, hierarchy.RootId, version, RelatedTemplate.Invalid(template)));

            PublishAssert.Rejected(response, RelatedExpectations.StatusFor(template), "ManagerService V" + version + " related republish");
            Db.Snapshot().AssertUnchangedFrom(before, "ManagerService V" + version + " rejected related republish");
        }

        [Test]
        public void Republish_WithChildInAnotherOrganization_IsRejectedUnchanged([Values(1, 2, 3, 4)] int version)
        {
            RelatedHierarchy hierarchy = RelatedHierarchy.Publish(Hosted);
            using (new ForeignOrganizationSurvey(Db, hierarchy.ChildId))
            {
                PublicationSnapshot before = Db.Snapshot();

                PublishResponse response = Manager(version).RePublish(
                    RelatedRequests.Republish(Hosted, hierarchy.RootId, version, RelatedTemplate.Hierarchy()));

                PublishAssert.Rejected(response, PublishRequests.OrganizationKeyInvalid, "ManagerService V" + version + " mixed-organization republish");
                Db.Snapshot().AssertUnchangedFrom(before, "ManagerService V" + version + " rejected mixed-organization republish");
            }
        }

        [Test]
        public void Republish_WithGrandchildInAnotherOrganization_IsRejectedUnchanged([Values(1, 4)] int version)
        {
            RelatedHierarchy hierarchy = RelatedHierarchy.Publish(Hosted);
            RelatedTemplate nested = RelatedTemplate.Hierarchy().WithNewChild().WithGrandchild();
            PublishAssert.Republished(
                Manager(version).RePublish(RelatedRequests.Republish(Hosted, hierarchy.RootId, version, nested)),
                hierarchy.RootId, "Creating the grandchild");
            System.Guid grandchildId = Db.Scalar<System.Guid>(
                "SELECT SurveyId FROM dbo.SurveyMetaData WHERE ViewId = 4 AND ParentId = @childId;", ("@childId", hierarchy.ChildId));

            using (new ForeignOrganizationSurvey(Db, grandchildId))
            {
                PublicationSnapshot before = Db.Snapshot();

                PublishResponse response = Manager(version).RePublish(
                    RelatedRequests.Republish(Hosted, hierarchy.RootId, version, nested));

                PublishAssert.Rejected(response, PublishRequests.OrganizationKeyInvalid, "ManagerService V" + version + " mixed-organization grandchild republish");
                Db.Snapshot().AssertUnchangedFrom(before, "ManagerService V" + version + " rejected mixed-organization grandchild republish");
            }
        }
    }
}
