using System;
using System.Linq;
using Epi.Web.Common.Message;
using Epi.Web.IntegrationTests.Hosting;
using Epi.Web.WCF.SurveyService;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests
{
    /// <summary>Read operations against the seeded survey, response and organization.</summary>
    [TestFixture]
    public sealed class ManagerServiceReadTests : HostedTestBase
    {
        [Test]
        public void GetSurveyInfo_ReturnsTheSeededSurvey([Values(1, 2, 3, 4)] int version)
        {
            var request = new SurveyInfoRequest();
            request.Criteria.OrganizationKey = Guid.Parse(Hosted.OrganizationKey);
            request.Criteria.UserPublishKey = Guid.Parse(Hosted.PublisherKey);
            request.Criteria.SurveyIdList.Add(Hosted.SeedSurveyId);

            SurveyInfoResponse response = Manager(version).Invoke(service => service.GetSurveyInfo(request));

            Assert.That(response.SurveyInfoList, Is.Not.Null);
            Assert.That(response.SurveyInfoList.Any(survey => survey.SurveyId == Hosted.SeedSurveyId && survey.SurveyName == "Synthetic survey"),
                Is.True, "V" + version + " did not return the seeded survey.");
        }

        [Test]
        public void GetSurveyAnswer_ReturnsTheSoftDeletedSeededResponse([Values(1, 2, 3, 4)] int version)
        {
            var request = new SurveyAnswerRequest();
            request.Criteria.SurveyId = Hosted.SeedSurveyId;
            request.Criteria.StatusId = -1;
            request.Criteria.PageNumber = -1;
            request.Criteria.PageSize = -1;
            request.Criteria.OrganizationKey = Guid.Parse(Hosted.OrganizationKey);
            request.Criteria.UserPublishKey = Guid.Parse(Hosted.PublisherKey);

            SurveyAnswerResponse response = Manager(version).Invoke(service => service.GetSurveyAnswer(request));

            Assert.That(response.SurveyResponseList, Is.Not.Null, "Message: " + response.Message);
            Assert.That(response.SurveyResponseList.Any(answer =>
                answer.ResponseId == Hosted.SeedResponseId && answer.SurveyId == Hosted.SeedSurveyId &&
                answer.Status == 0 && answer.XML.Contains("updated")),
                Is.True, "V" + version + " did not return the seeded response. Message: " + response.Message);
        }

        [Test]
        public void GetOrganizationInfo_ReturnsTheSyntheticOrganization()
        {
            var request = new OrganizationRequest { AdminSecurityKey = Guid.Parse(Hosted.AdminKey) };

            OrganizationResponse response = Manager(1).Invoke(service => service.GetOrganizationInfo(request));

            Assert.That(response.OrganizationList, Is.Not.Null);
            Assert.That(response.OrganizationList.Any(organization => organization.Organization == "Synthetic organization"), Is.True);
        }

        [Test]
        public void GetSurveyControlList_ReturnsTheSeededQuestion([Values(2, 3)] int version)
        {
            var request = new SurveyControlsRequest { SurveyId = Hosted.SeedSurveyId };

            SurveyControlsResponse response = version == 2
                ? Wcf.Invoke<IManagerServiceV2, SurveyControlsResponse>(
                    Hosted.Address(Wcf.Mvc, ManagerEndpoints.V2), Hosted.SharedKey, service => service.GetSurveyControlList(request))
                : Wcf.Invoke<IManagerServiceV3, SurveyControlsResponse>(
                    Hosted.Address(Wcf.Mvc, ManagerEndpoints.V3), Hosted.SharedKey, service => service.GetSurveyControlList(request));

            Assert.That(response.SurveyControlList, Is.Not.Null);
            Assert.That(response.SurveyControlList.Any(control => control.ControlId == "Question1" && control.ControlPrompt == "Synthetic question"),
                Is.True, "V" + version + " did not return the seeded Question1 control.");
        }

        [Test]
        public void ValidateOrganization_AcceptsTheSeededOrganizationKey()
        {
            var request = new OrganizationRequest();
            request.Organization.OrganizationKey = Hosted.OrganizationKey;

            Assert.That(ManagerV4(service => service.ValidateOrganization(request)), Is.True);
        }

        [Test]
        public void ValidateOrganization_RejectsAnUnknownOrganizationKey()
        {
            var request = new OrganizationRequest();
            request.Organization.OrganizationKey = Guid.NewGuid().ToString();

            Assert.That(ManagerV4(service => service.ValidateOrganization(request)), Is.False);
        }

        [Test]
        public void GetAllSurveysByOrgKey_ListsTheSeededSurvey()
        {
            SurveyInfoResponse response = ManagerV4(service => service.GetAllSurveysByOrgKey(Hosted.OrganizationKey));

            Assert.That(response.SurveyInfoList, Is.Not.Null);
            Assert.That(response.SurveyInfoList.Any(survey => survey.SurveyId == Hosted.SeedSurveyId), Is.True);
        }
    }
}
