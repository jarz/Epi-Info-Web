using System;
using Epi.Web.Common.Message;
using Epi.Web.IntegrationTests.Database;
using Epi.Web.IntegrationTests.Publishing;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests
{
    [TestFixture]
    public sealed class ManagerOrganizationIsolationTests : HostedTestBase
    {
        private Guid surveyId;

        [SetUp]
        public void PublishSurveyWithResponse()
        {
            surveyId = SingleViewSurveys.Publish(Hosted);
            SingleViewSurveys.InsertResponse(Db, surveyId);
        }

        [Test]
        public void Republish_WithUnknownOrganizationKey_IsRejectedUnchanged([Values(1, 2, 3, 4)] int version)
        {
            PublicationSnapshot before = Db.Snapshot();
            PublishRequest request = SingleViewSurveys.RejectedRepublishRequest(Hosted, surveyId, version, relatedViews: false);
            request.SurveyInfo.OrganizationKey = Guid.NewGuid();

            PublishResponse response = Manager(version).RePublish(request);

            PublishAssert.Rejected(response, PublishRequests.OrganizationKeyInvalid, "Unknown organization republish V" + version);
            Db.Snapshot().AssertUnchangedFrom(before, "Unknown organization republish V" + version);
        }

        [Test]
        public void Republish_ByAnotherOrganization_IsRejectedUnchanged(
            [Values(1, 2, 3, 4)] int version, [Values(false, true)] bool relatedViews)
        {
            var validation = new OrganizationRequest();
            validation.Organization.OrganizationKey = Hosted.ForeignOrganizationKey;
            Assert.That(ManagerV4(service => service.ValidateOrganization(validation)), Is.True,
                "The other synthetic organization's key must be valid for this test to be meaningful.");
            PublicationSnapshot before = Db.Snapshot();
            PublishRequest request = SingleViewSurveys.RejectedRepublishRequest(Hosted, surveyId, version, relatedViews);
            request.SurveyInfo.OrganizationKey = Guid.Parse(Hosted.ForeignOrganizationKey);

            PublishResponse response = Manager(version).RePublish(request);

            PublishAssert.Rejected(response, PublishRequests.OrganizationKeyInvalid, "Foreign organization republish V" + version);
            Db.Snapshot().AssertUnchangedFrom(before, "Foreign organization republish V" + version);
        }

        [Test]
        public void Republish_OfMissingSurvey_IsRejectedUnchanged([Values(1, 2, 3, 4)] int version)
        {
            Guid missingSurveyId = Guid.NewGuid();
            Assert.That(Db.Scalar<int>("SELECT COUNT(*) FROM dbo.SurveyMetaData WHERE SurveyId = @id;", ("@id", missingSurveyId)), Is.EqualTo(0));
            PublicationSnapshot before = Db.Snapshot();
            PublishRequest request = SingleViewSurveys.RejectedRepublishRequest(Hosted, missingSurveyId, version, relatedViews: false);

            PublishResponse response = Manager(version).RePublish(request);

            PublishAssert.Rejected(response, PublishRequests.OrganizationKeyInvalid, "Missing survey republish V" + version);
            Db.Snapshot().AssertUnchangedFrom(before, "Missing survey republish V" + version);
            Assert.That(Db.Scalar<int>("SELECT COUNT(*) FROM dbo.SurveyMetaData WHERE SurveyId = @id;", ("@id", missingSurveyId)), Is.EqualTo(0));
        }

        [Test]
        public void Republish_WhenOwningOrganizationIsDisabled_IsRejectedUnchanged([Values(1, 2, 3, 4)] int version)
        {
            using (new DisabledOrganization(Db, surveyId))
            {
                PublicationSnapshot before = Db.Snapshot();
                PublishRequest request = SingleViewSurveys.RejectedRepublishRequest(Hosted, surveyId, version, relatedViews: false);

                PublishResponse response = Manager(version).RePublish(request);

                PublishAssert.Rejected(response, PublishRequests.OrganizationKeyInvalid, "Disabled organization republish V" + version);
                Db.Snapshot().AssertUnchangedFrom(before, "Disabled organization republish V" + version);
            }
        }
    }
}
