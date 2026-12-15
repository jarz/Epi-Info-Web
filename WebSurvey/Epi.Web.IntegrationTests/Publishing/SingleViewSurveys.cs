using System;
using System.ServiceModel;
using Epi.Web.Common.DTO;
using Epi.Web.Common.Message;
using Epi.Web.IntegrationTests.Database;
using Epi.Web.IntegrationTests.Hosting;
using NUnit.Framework;
using CustomFault = Epi.Web.Common.Exception.CustomFaultException;

namespace Epi.Web.IntegrationTests.Publishing
{
    internal static class PublishAssert
    {
        public static void Rejected(PublishResponse response, string expectedStatus, string because)
        {
            Assert.That(response, Is.Not.Null, because);
            Assert.That(response.PublishInfo, Is.Not.Null, because);
            Assert.That(response.PublishInfo.IsPulished, Is.False, because);
            Assert.That(response.PublishInfo.StatusText, Is.EqualTo(expectedStatus), because);
        }

        /// <summary>Asserts that a republish succeeded and reports the root survey's URL.</summary>
        public static void Republished(PublishResponse response, Guid rootId, string because)
        {
            Assert.That(response, Is.Not.Null, because);
            Assert.That(response.PublishInfo, Is.Not.Null, because);
            Assert.That(response.PublishInfo.IsPulished, Is.True, because + " (status: " + response.PublishInfo.StatusText + ")");
            Assert.That(response.PublishInfo.URL, Does.EndWith(rootId.ToString("D")).IgnoreCase, because);
        }

        /// <summary>Asserts that the call faults with a CustomFaultException whose message contains the text.</summary>
        public static void Faulted(Func<PublishResponse> call, string expectedMessage, string because)
        {
            var fault = Assert.Throws<FaultException<CustomFault>>(() => call(), because);
            Assert.That(fault.Detail, Is.Not.Null, because);
            Assert.That(fault.Detail.CustomMessage, Does.Contain(expectedMessage), because);
        }

        /// <summary>Asserts a successful publish and returns the ID reported for the given view.</summary>
        public static Guid PublishedView(PublishResponse response, int viewId, int expectedViewCount, string because)
        {
            Assert.That(response, Is.Not.Null, because);
            PublishInfoDTO info = response.PublishInfo;
            Assert.That(info, Is.Not.Null, because);
            Assert.That(info.IsPulished, Is.True, because + " (status: " + info.StatusText + ")");
            Assert.That(info.ViewIdAndFormIdList, Is.Not.Null, because);
            Assert.That(info.ViewIdAndFormIdList.Count, Is.EqualTo(expectedViewCount), because);
            string id;
            Assert.That(info.ViewIdAndFormIdList.TryGetValue(viewId, out id), Is.True, because + ": view " + viewId + " missing.");
            Guid parsed;
            Assert.That(Guid.TryParse(id, out parsed) && parsed != Guid.Empty, Is.True, because + ": invalid survey ID.");
            return parsed;
        }
    }

    /// <summary>Publishes self-contained single-view surveys and seeds a response for preservation checks.</summary>
    internal static class SingleViewSurveys
    {
        public static Guid Publish(HostedEnvironment environment, int version = 1)
        {
            PublishRequest request = PublishRequests.Create(environment.OrganizationKey, environment.PublisherKey);
            PublishResponse response = new ManagerClient(environment, version).Publish(request);
            Guid surveyId = PublishAssert.PublishedView(response, 71, 1, "Single-view publish");
            Assert.That(response.PublishInfo.URL, Does.EndWith(surveyId.ToString("D")).IgnoreCase,
                "The publish URL must end with the new survey ID.");
            return surveyId;
        }

        public static Guid InsertResponse(PublishingDatabase db, Guid surveyId)
        {
            Guid responseId = Guid.NewGuid();
            int rows = db.Execute(@"
INSERT dbo.SurveyResponse (ResponseId, SurveyId, DateUpdated, StatusId, ResponseXML, ResponseJson,
    DateCreated, IsDraftMode, RecordSourceId)
VALUES (@responseId, @surveyId, '2026-01-03T00:00:00', 1,
    '<SurveyResponse><Page><PublishQuestion>Original synthetic answer</PublishQuestion></Page></SurveyResponse>',
    '{""PublishQuestion"":""Original synthetic answer""}', '2026-01-03T00:00:00', 1, 4);",
                ("@responseId", responseId), ("@surveyId", surveyId));
            Assert.That(rows, Is.EqualTo(1), "Could not insert the synthetic response.");
            return responseId;
        }

        /// <summary>Builds the republish request used by the original probe: one extra question and updated text.</summary>
        public static PublishRequest RepublishRequest(HostedEnvironment environment, Guid surveyId, int version)
        {
            PublishRequest request = PublishRequests.Create(environment.OrganizationKey, environment.PublisherKey);
            request.SurveyInfo.SurveyId = surveyId.ToString("D");
            string suffix = version == 1 ? "" : " V" + version;
            request.SurveyInfo.SurveyName = "Synthetic republished survey" + suffix;
            request.SurveyInfo.IntroductionText = "Updated synthetic introduction" + suffix;
            request.SurveyInfo.XML = "<Template><Project><View ViewId=\"71\" Name=\"PublishProbe\"><Page PageId=\"1\">" +
                "<Field Name=\"PublishQuestion\" FieldTypeId=\"1\" PageId=\"1\" />" +
                "<Field Name=\"NewQuestion" + (version == 1 ? "" : "V" + version) + "\" FieldTypeId=\"1\" PageId=\"1\" /></Page></View></Project></Template>";
            return request;
        }

        public static PublishRequest RejectedRepublishRequest(HostedEnvironment environment, Guid surveyId, int version, bool relatedViews)
        {
            PublishRequest request = RepublishRequest(environment, surveyId, version);
            request.SurveyInfo.SurveyName = "Synthetic rejected republish";
            request.SurveyInfo.IntroductionText = "Rejected introduction";
            request.SurveyInfo.XML = relatedViews
                ? "<Template><Project><View ViewId=\"71\" Name=\"RejectedChange\"><Page PageId=\"1\" /></View><View ViewId=\"72\" Name=\"RejectedChild\"><Page PageId=\"1\" /></View></Project></Template>"
                : "<Template><Project><View ViewId=\"71\" Name=\"RejectedChange\"><Page PageId=\"1\" /></View></Project></Template>";
            return request;
        }
    }
}
