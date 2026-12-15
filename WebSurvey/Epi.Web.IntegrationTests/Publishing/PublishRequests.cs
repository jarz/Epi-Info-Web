using System;
using Epi.Web.Common.Message;

namespace Epi.Web.IntegrationTests.Publishing
{
    internal static class PublishRequests
    {
        public const string SingleViewTemplate =
            "<Template><Project><View ViewId=\"71\" Name=\"PublishProbe\"><Page PageId=\"1\"><Field Name=\"PublishQuestion\" FieldTypeId=\"1\" PageId=\"1\" /></Page></View></Project></Template>";

        public const string SqlProjectConnection = "Data Source=synthetic.invalid;Initial Catalog=SyntheticPublished;Integrated Security=True";
        public const string SqlProjectRepublishConnection = "Data Source=synthetic.invalid;Initial Catalog=SyntheticRepublished;Integrated Security=True";
        public const string SqlProjectFailedRepublishConnection = "Data Source=synthetic.invalid;Initial Catalog=SyntheticFailedRepublish;Integrated Security=True";

        public const string OrganizationKeyInvalid = "Organization Key is invalid.";
        public const string RequiredFieldsMissing = "One or more survey required fields are missing values.";
        public const string InvalidRelatedViews = "Survey template contains invalid related views.";
        public const string PublishFailed = "An Error has occurred while publishing your survey.";

        public static PublishRequest Create(string organizationKey, string publisherKey)
        {
            var request = new PublishRequest();
            request.SurveyInfo.SurveyName = "Synthetic published survey";
            request.SurveyInfo.SurveyNumber = "synthetic-publish";
            request.SurveyInfo.SurveyType = 1;
            request.SurveyInfo.OrganizationName = "Synthetic organization";
            request.SurveyInfo.DepartmentName = "Synthetic department";
            request.SurveyInfo.IntroductionText = "Synthetic introduction";
            request.SurveyInfo.ExitText = "Synthetic exit";
            request.SurveyInfo.XML = SingleViewTemplate;
            request.SurveyInfo.OrganizationKey = Guid.Parse(organizationKey);
            request.SurveyInfo.UserPublishKey = Guid.Parse(publisherKey);
            request.SurveyInfo.StartDate = new DateTime(2026, 1, 2);
            request.SurveyInfo.ClosingDate = new DateTime(2027, 1, 2);
            request.SurveyInfo.IsDraftMode = true;
            request.SurveyInfo.ViewId = 71;
            return request;
        }
    }
}
