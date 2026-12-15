using System;
using Epi.Web.Common.Message;
using Epi.Web.IntegrationTests.Hosting;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests.Publishing
{
    internal static class RelatedExpectations
    {
        public static string StatusFor(InvalidRelatedTemplate template)
        {
            return template == InvalidRelatedTemplate.MissingChildName
                ? PublishRequests.RequiredFieldsMissing
                : PublishRequests.InvalidRelatedViews;
        }
    }

    internal static class RelatedRequests
    {
        public static PublishRequest Publish(HostedEnvironment environment, int version, RelatedTemplate template, bool sqlProject = false)
        {
            PublishRequest request = PublishRequests.Create(environment.OrganizationKey, environment.PublisherKey);
            request.SurveyInfo.SurveyName = "Synthetic fresh related V" + version;
            request.SurveyInfo.XML = template.Xml;
            if (sqlProject)
            {
                request.SurveyInfo.IsSqlProject = true;
                request.SurveyInfo.DBConnectionString = PublishRequests.SqlProjectConnection;
            }
            return request;
        }

        /// <summary>Republish uses a different catalog name so datasource updates are observable; failure cases use their own.</summary>
        public static PublishRequest Republish(
            HostedEnvironment environment, Guid rootId, int version, RelatedTemplate template,
            bool sqlProject = false, bool failureCatalog = false)
        {
            PublishRequest request = PublishRequests.Create(environment.OrganizationKey, environment.PublisherKey);
            request.SurveyInfo.SurveyId = rootId.ToString("D");
            request.SurveyInfo.SurveyName = RepublishedName(version);
            request.SurveyInfo.IntroductionText = RepublishedIntroduction(version);
            request.SurveyInfo.XML = template.Xml;
            if (sqlProject)
            {
                request.SurveyInfo.IsSqlProject = true;
                request.SurveyInfo.DBConnectionString = failureCatalog
                    ? PublishRequests.SqlProjectFailedRepublishConnection
                    : PublishRequests.SqlProjectRepublishConnection;
            }
            return request;
        }

        public static string RepublishedName(int version)
        {
            return "Synthetic related republish V" + version;
        }

        public static string RepublishedIntroduction(int version)
        {
            return "Related republish verified V" + version;
        }
    }

    /// <summary>A related root and child published through the hosted ManagerService.</summary>
    internal sealed class RelatedHierarchy
    {
        public Guid RootId { get; private set; }
        public Guid ChildId { get; private set; }

        public static RelatedHierarchy Publish(HostedEnvironment environment, int version = 1, bool sqlProject = false)
        {
            PublishRequest request = RelatedRequests.Publish(environment, version, RelatedTemplate.Hierarchy(), sqlProject);
            PublishResponse response = new ManagerClient(environment, version).Publish(request);
            const string because = "Publishing the related fixture hierarchy";
            Guid rootId = PublishAssert.PublishedView(response, 1, 2, because);
            Guid childId = PublishAssert.PublishedView(response, 2, 2, because);
            Assert.That(childId, Is.Not.EqualTo(rootId), because + ": root and child IDs must differ.");
            Assert.That(response.PublishInfo.URL, Does.EndWith(rootId.ToString("D")).IgnoreCase, because + ": the URL must end with the root ID.");
            return new RelatedHierarchy { RootId = rootId, ChildId = childId };
        }
    }
}
