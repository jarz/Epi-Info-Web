using System;
using Epi.Web.Common.Message;
using Epi.Web.IntegrationTests.Database;
using Epi.Web.IntegrationTests.Publishing;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests
{
    [TestFixture]
    public sealed class SingleViewPublishingTests : HostedTestBase
    {
        [Test]
        public void Publish_WithUnknownOrganization_IsRejectedAndInsertsNothing()
        {
            PublicationSnapshot before = Db.Snapshot();
            PublishRequest request = PublishRequests.Create(Hosted.OrganizationKey, Hosted.PublisherKey);
            request.SurveyInfo.SurveyName = "Synthetic rejected survey";
            request.SurveyInfo.OrganizationKey = Guid.NewGuid();

            PublishResponse response = Manager(1).Publish(request);

            PublishAssert.Rejected(response, PublishRequests.OrganizationKeyInvalid, "Unknown organization publish");
            Db.Snapshot().AssertUnchangedFrom(before, "Rejected publish");
            Assert.That(Db.Scalar<int>("SELECT COUNT(*) FROM dbo.SurveyMetaData WHERE SurveyName = 'Synthetic rejected survey';"), Is.EqualTo(0));
        }

        [Test]
        public void Publish_PersistsSurveyFieldsAndOrganizationExactlyOnce()
        {
            int surveysBefore = Db.SurveyCount();

            Guid publishedId = SingleViewSurveys.Publish(Hosted);

            Assert.That(Db.SurveyCount(), Is.EqualTo(surveysBefore + 1), "Publish must insert exactly one survey.");
            int matching = Db.Scalar<int>(@"
SELECT COUNT(*)
FROM dbo.SurveyMetaData s
INNER JOIN dbo.SurveyMetaData seed ON seed.SurveyId = @seedId AND seed.OrganizationId = s.OrganizationId
WHERE s.SurveyId = @publishedId
  AND s.SurveyName = 'Synthetic published survey'
  AND s.SurveyNumber = 'synthetic-publish'
  AND s.SurveyTypeId = 1
  AND s.UserPublishKey = @publisherKey
  AND s.OrganizationName = 'Synthetic organization'
  AND s.DepartmentName = 'Synthetic department'
  AND s.IntroductionText = 'Synthetic introduction'
  AND s.ExitText = 'Synthetic exit'
  AND s.StartDate = '2026-01-02T00:00:00'
  AND s.ClosingDate = '2027-01-02T00:00:00'
  AND s.IsDraftMode = 1
  AND s.ViewId = 71
  AND s.IsSQLProject = 0
  AND s.TemplateXML.exist('/Template/Project/View[@ViewId=""71"" and @Name=""PublishProbe""]/Page[@PageId=""1""]/Field[@Name=""PublishQuestion"" and @FieldTypeId=""1""]') = 1;",
                ("@seedId", Guid.Parse(Hosted.SeedSurveyId)),
                ("@publishedId", publishedId),
                ("@publisherKey", Guid.Parse(Hosted.PublisherKey)));
            Assert.That(matching, Is.EqualTo(1), "The published survey row did not match the submitted fields.");
        }

        [Test]
        public void Republish_UpdatesSurveyAndPreservesResponse([Values(1, 2, 3, 4)] int version)
        {
            Guid surveyId = SingleViewSurveys.Publish(Hosted);
            Guid responseId = SingleViewSurveys.InsertResponse(Db, surveyId);
            int surveysBefore = Db.SurveyCount();

            PublishRequest request = SingleViewSurveys.RepublishRequest(Hosted, surveyId, version);
            PublishResponse response = Manager(version).RePublish(request);

            Guid returned = PublishAssert.PublishedView(response, 71, 1, "Republish V" + version);
            Assert.That(returned, Is.EqualTo(surveyId), "Republish must return the original survey ID.");
            Assert.That(response.PublishInfo.URL, Does.EndWith(surveyId.ToString("D")).IgnoreCase);
            Assert.That(Db.SurveyCount(), Is.EqualTo(surveysBefore), "Republish must not add surveys.");

            string suffix = version == 1 ? "" : " V" + version;
            int updated = Db.Scalar<int>(@"
SELECT COUNT(*)
FROM dbo.SurveyMetaData s
INNER JOIN dbo.SurveyMetaData seed ON seed.SurveyId = @seedId AND seed.OrganizationId = s.OrganizationId
WHERE s.SurveyId = @surveyId AND s.SurveyName = @surveyName
  AND s.IntroductionText = @introduction AND s.UserPublishKey = @publisherKey AND s.ViewId = 71
  AND s.TemplateXML.exist('/Template/Project/View[@ViewId=""71""]/Page/Field[@Name=""PublishQuestion""]') = 1
  AND s.TemplateXML.exist('/Template/Project/View[@ViewId=""71""]/Page/Field[@Name=sql:variable(""@fieldName"")]') = 1;",
                ("@seedId", Guid.Parse(Hosted.SeedSurveyId)),
                ("@surveyId", surveyId),
                ("@surveyName", "Synthetic republished survey" + suffix),
                ("@introduction", "Updated synthetic introduction" + suffix),
                ("@publisherKey", Guid.Parse(Hosted.PublisherKey)),
                ("@fieldName", "NewQuestion" + (version == 1 ? "" : "V" + version)));
            Assert.That(updated, Is.EqualTo(1), "Republish did not persist the survey update.");

            int preserved = Db.Scalar<int>(@"
SELECT COUNT(*) FROM dbo.SurveyResponse
WHERE ResponseId = @responseId AND SurveyId = @surveyId AND StatusId = 1 AND IsDraftMode = 1
  AND ResponseXML.exist('/SurveyResponse/Page/PublishQuestion[text()=""Original synthetic answer""]') = 1
  AND ResponseJson = '{""PublishQuestion"":""Original synthetic answer""}';",
                ("@responseId", responseId), ("@surveyId", surveyId));
            Assert.That(preserved, Is.EqualTo(1), "Republish changed the existing response.");
            Assert.That(Db.Scalar<int>("SELECT COUNT(*) FROM dbo.SurveyResponse WHERE SurveyId = @surveyId;", ("@surveyId", surveyId)), Is.EqualTo(1));
        }
    }
}
