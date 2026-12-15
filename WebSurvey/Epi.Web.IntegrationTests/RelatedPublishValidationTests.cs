using Epi.Web.Common.Message;
using Epi.Web.IntegrationTests.Database;
using Epi.Web.IntegrationTests.Publishing;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests
{
    /// <summary>Rejected related-survey publishes must not write anything, on every ManagerService version.</summary>
    [TestFixture]
    public sealed class RelatedPublishValidationTests : HostedTestBase
    {
        [Test]
        public void Publish_WithUnknownOrganizationKey_IsRejectedUnchanged([Values(1, 2, 3, 4)] int version)
        {
            PublishRequest request = RelatedRequests.Publish(Hosted, version, RelatedTemplate.Hierarchy());
            request.SurveyInfo.OrganizationKey = System.Guid.NewGuid();

            AssertRejectedUnchanged(version, request, PublishRequests.OrganizationKeyInvalid);
        }

        [Test]
        public void Publish_WithoutSurveyName_IsRejectedUnchanged([Values(1, 2, 3, 4)] int version)
        {
            PublishRequest request = RelatedRequests.Publish(Hosted, version, RelatedTemplate.Hierarchy());
            request.SurveyInfo.SurveyName = "";

            AssertRejectedUnchanged(version, request, PublishRequests.RequiredFieldsMissing);
        }

        [Test]
        public void Publish_WithInvalidTemplate_IsRejectedUnchanged(
            [Values(1, 2, 3, 4)] int version, [Values] InvalidRelatedTemplate template)
        {
            PublishRequest request = RelatedRequests.Publish(Hosted, version, RelatedTemplate.Invalid(template));

            AssertRejectedUnchanged(version, request, RelatedExpectations.StatusFor(template));
        }

        private void AssertRejectedUnchanged(int version, PublishRequest request, string expectedStatus)
        {
            PublicationSnapshot before = Db.Snapshot();

            PublishResponse response = Manager(version).Publish(request);

            PublishAssert.Rejected(response, expectedStatus, "ManagerService V" + version + " related publish");
            Db.Snapshot().AssertUnchangedFrom(before, "ManagerService V" + version + " rejected related publish");
        }
    }
}
