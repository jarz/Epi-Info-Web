using System;
using System.Linq;
using System.ServiceModel;
using Epi.Web.Common.Message;
using Epi.Web.IntegrationTests.Hosting;
using Epi.Web.WCF.SurveyService;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests
{
    /// <summary>The shared-key DataService endpoint that the MVC application uses to read survey responses.</summary>
    [TestFixture]
    public sealed class DataServiceContractTests : HostedTestBase
    {
        private const string DataServiceFile = "SurveyDataService.svc";
        private const string LegacyLoginNotice = "Please login and provide user credentials before accessing these methods.";

        private TResult DataService<TResult>(Func<IDataService, TResult> call, string sharedKey)
        {
            return Wcf.Invoke(Hosted.RootAddress(DataServiceFile), sharedKey, call);
        }

        [Test]
        public void HasResponse_ForSeededResponse_IsTrue()
        {
            Assert.That(DataService(service => service.HasResponse(Hosted.SeedSurveyId, Hosted.SeedResponseId), Hosted.SharedKey), Is.True);
        }

        [Test]
        public void HasResponse_ForUnknownResponse_IsFalse()
        {
            Assert.That(DataService(service => service.HasResponse(Hosted.SeedSurveyId, Guid.NewGuid().ToString()), Hosted.SharedKey), Is.False);
        }

        [Test]
        public void GetSurveyAnswer_ForSeededResponse_ReturnsTheSoftDeletedResponseWithTheLegacyLoginNotice()
        {
            var request = new SurveyAnswerRequest { ClientTag = "ABC123" };
            request.Criteria.SurveyAnswerIdList.Add(Hosted.SeedResponseId);
            request.Criteria.UserPublishKey = Guid.Parse(Hosted.PublisherKey);

            SurveyAnswerResponse response = DataService(service => service.GetSurveyAnswer(request), Hosted.SharedKey);

            Assert.That(response.SurveyResponseList, Is.Not.Null);
            Assert.That(response.SurveyResponseList.Any(answer =>
                answer.ResponseId == Hosted.SeedResponseId && answer.Status == 0 && answer.XML.Contains("updated")),
                Is.True, "DataService did not return the seeded soft-deleted response.");
            Assert.That(response.Message, Is.EqualTo(LegacyLoginNotice));
        }

        [Test]
        public void HasResponse_WithWrongSharedKey_IsDenied()
        {
            Assert.That(
                () => DataService(service => service.HasResponse(Hosted.SeedSurveyId, Hosted.SeedResponseId), Hosted.WrongSharedKey()),
                Throws.InstanceOf<FaultException>().And.Message.Contains("Access denied."));
        }
    }
}
