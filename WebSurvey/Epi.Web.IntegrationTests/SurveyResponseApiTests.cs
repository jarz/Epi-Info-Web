using System;
using System.Collections.Generic;
using System.Linq;
using System.Xml.Linq;
using Epi.Web.IntegrationTests.Hosting;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests
{
    /// <summary>The SurveyResponseApi Web API: routed only when SurveyAPIIntegration is on, authenticated by the SurveyId header.</summary>
    [TestFixture]
    public sealed class SurveyResponseApiTests : HostedTestBase
    {
        private const int CompletedStatus = 3;
        private const int WebApiRecordSource = 3;
        private const string UnknownSurveyId = "5b0b1d6e-3f5c-4a8f-9d0e-7a1c2b3d4e5f";

        [SetUp]
        public void EnsureDeletedStatusExists()
        {
            // A soft delete writes StatusId 0, which needs a lk_Status row that the shipped schema does not seed.
            Db.Execute("IF NOT EXISTS (SELECT 1 FROM dbo.lk_Status WHERE StatusId = 0) INSERT dbo.lk_Status(StatusId, Status) VALUES (0, 'Synthetic deleted');");
        }

        private ApiResult Enabled(string method, string surveyHeader, string body)
        {
            return ResponseApi.Send(Hosted, ResponseApi.EnabledApplication, method, surveyHeader, body);
        }

        private Guid CreateResponse(string answer)
        {
            Guid id = Guid.NewGuid();
            ApiResult created = Enabled("POST", Hosted.SeedSurveyId, ResponseApi.Body("responseid", id, answer));
            Assert.That(created.Status, Is.EqualTo(201), created.ToString());
            return id;
        }

        private void AssertRow(Guid id, int expectedStatusId, string expectedAnswer)
        {
            List<object[]> rows = Db.Rows(
                "SELECT SurveyId, StatusId, RecordSourceId, CONVERT(nvarchar(max), ResponseXML) FROM dbo.SurveyResponse WHERE ResponseId = @id;",
                ("@id", id));
            Assert.That(rows, Has.Count.EqualTo(1), "Expected exactly one row for " + id);
            object[] row = rows[0];
            XElement answer = XDocument.Parse((string)row[3]).Descendants("ResponseDetail")
                .SingleOrDefault(element => (string)element.Attribute("QuestionName") == "Question1");
            Assert.That(row[0], Is.EqualTo(Guid.Parse(Hosted.SeedSurveyId)));
            Assert.That(row[1], Is.EqualTo(expectedStatusId));
            Assert.That(row[2], Is.EqualTo(WebApiRecordSource));
            Assert.That(answer, Is.Not.Null);
            Assert.That(answer.Value, Is.EqualTo(expectedAnswer));
        }

        private void AssertNoRow(Guid id)
        {
            Assert.That(Db.Scalar<int>("SELECT COUNT(*) FROM dbo.SurveyResponse WHERE ResponseId = @id;", ("@id", id)), Is.EqualTo(0));
        }

        private static void AssertLocation(ApiResult result, Guid id)
        {
            Assert.That(result.Location, Does.EndWith("/integrated/api/SurveyResponseApi/" + id).IgnoreCase);
        }

        [Test]
        public void Api_WhenSurveyApiIntegrationIsDisabled_IsUnroutedAndWritesNothing([Values("POST", "PUT", "DELETE")] string method)
        {
            Guid id = Guid.NewGuid();

            ApiResult result = ResponseApi.Send(Hosted, ResponseApi.DisabledApplication, method, Hosted.SeedSurveyId,
                ResponseApi.Body("responseid", id, "API disabled answer"));

            Assert.That(result.Status, Is.EqualTo(404), result.ToString());
            AssertNoRow(id);
        }

        [Test]
        public void Post_WhenSurveyApiIntegrationIsDisabledWithoutSurveyIdHeader_IsUnrouted()
        {
            Guid id = Guid.NewGuid();

            ApiResult result = ResponseApi.Send(Hosted, ResponseApi.DisabledApplication, "POST", null,
                ResponseApi.Body("responseid", id, "API disabled answer"));

            Assert.That(result.Status, Is.EqualTo(404), result.ToString());
            AssertNoRow(id);
        }

        [TestCase(null, 400, "Access denied")]
        [TestCase("not-a-guid", 401, "Authentication failed")]
        [TestCase(UnknownSurveyId, 401, "Authentication failed")]
        public void Post_WithUnusableSurveyIdHeader_IsRejectedWithoutWriting(string surveyHeader, int expectedStatus, string expectedText)
        {
            Guid id = Guid.NewGuid();

            ApiResult result = Enabled("POST", surveyHeader, ResponseApi.Body("responseid", id, "API created answer"));

            Assert.That(result.Status, Is.EqualTo(expectedStatus), result.ToString());
            Assert.That(result.Body, Does.Contain(expectedText));
            AssertNoRow(id);
        }

        [Test]
        public void Post_CreatesACompletedResponse()
        {
            Guid id = Guid.NewGuid();

            ApiResult created = Enabled("POST", Hosted.SeedSurveyId, ResponseApi.Body("responseid", id, "API created answer"));

            Assert.That(created.Status, Is.EqualTo(201), created.ToString());
            AssertLocation(created, id);
            Assert.That((string)created.Json["Status"], Is.EqualTo("Success"));
            Assert.That((string)created.Json["SurveyResponseID"], Is.EqualTo(id.ToString()));
            Assert.That((string)created.Json["SurveyResponsePassCode"], Is.Not.Null.And.Not.Empty);
            AssertRow(id, CompletedStatus, "API created answer");
        }

        [Test]
        public void Post_ForAnExistingResponse_IsRefusedAndKeepsTheAnswer()
        {
            Guid id = CreateResponse("API created answer");

            ApiResult repeated = Enabled("POST", Hosted.SeedSurveyId, ResponseApi.Body("responseid", id, "API repeated answer"));

            Assert.That(repeated.Status, Is.EqualTo(403), repeated.ToString());
            Assert.That(repeated.Body, Does.Contain("Response not generated"));
            AssertRow(id, CompletedStatus, "API created answer");
        }

        [Test]
        public void Put_UpdatesAnExistingResponse()
        {
            Guid id = CreateResponse("API created answer");

            ApiResult updated = Enabled("PUT", Hosted.SeedSurveyId, ResponseApi.Body("id", id, "API updated answer"));

            Assert.That(updated.Status, Is.EqualTo(200), updated.ToString());
            Assert.That((string)updated.Json["Status"], Is.EqualTo("Success"));
            AssertLocation(updated, id);
            AssertRow(id, CompletedStatus, "API updated answer");
        }

        [Test]
        public void Put_CreatesAMissingResponse()
        {
            Guid id = Guid.NewGuid();

            ApiResult created = Enabled("PUT", Hosted.SeedSurveyId, ResponseApi.Body("responseid", id, "API put created answer"));

            Assert.That(created.Status, Is.EqualTo(201), created.ToString());
            Assert.That((string)created.Json["Status"], Is.EqualTo("Created"));
            AssertRow(id, CompletedStatus, "API put created answer");
        }

        [Test]
        public void Delete_SoftDeletesTheResponseAndKeepsItsXml()
        {
            Guid id = CreateResponse("API updated answer");

            ApiResult deleted = Enabled("DELETE", Hosted.SeedSurveyId, "{\"responseid\":\"" + id + "\"}");

            Assert.That(deleted.Status, Is.EqualTo(200), deleted.ToString());
            Assert.That(deleted.Body, Does.Match(@"Response Deleted\."));
            AssertRow(id, 0, "API updated answer");
        }

        [Test]
        public void Delete_OfAnUnknownResponse_IsRefusedAndWritesNothing()
        {
            Guid id = Guid.NewGuid();

            ApiResult deleted = Enabled("DELETE", Hosted.SeedSurveyId, "{\"responseid\":\"" + id + "\"}");

            Assert.That(deleted.Status, Is.EqualTo(403), deleted.ToString());
            Assert.That(deleted.Body, Does.Contain("Response does not exist"));
            AssertNoRow(id);
        }

        [Test]
        public void Put_AfterDelete_RevivesTheResponse()
        {
            Guid id = CreateResponse("API created answer");
            Assert.That(Enabled("DELETE", Hosted.SeedSurveyId, "{\"responseid\":\"" + id + "\"}").Status, Is.EqualTo(200));

            ApiResult revived = Enabled("PUT", Hosted.SeedSurveyId, ResponseApi.Body("responseid", id, "API revived answer"));

            Assert.That(revived.Status, Is.EqualTo(200), revived.ToString());
            AssertRow(id, CompletedStatus, "API revived answer");
        }
    }
}
