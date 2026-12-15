using System;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests.Database
{
    /// <summary>Disables the organization that owns a survey and re-enables it on disposal.</summary>
    internal sealed class DisabledOrganization : IDisposable
    {
        private readonly PublishingDatabase db;
        private readonly Guid surveyId;

        public DisabledOrganization(PublishingDatabase db, Guid surveyId)
        {
            this.db = db;
            this.surveyId = surveyId;
            int rows = db.Execute(@"
UPDATE dbo.Organization SET IsEnabled = 0
WHERE OrganizationId = (SELECT OrganizationId FROM dbo.SurveyMetaData WHERE SurveyId = @surveyId)
  AND IsEnabled = 1;", ("@surveyId", surveyId));
            Assert.That(rows, Is.EqualTo(1), "Could not disable the synthetic survey organization.");
        }

        public void Dispose()
        {
            int rows = db.Execute(@"
UPDATE dbo.Organization SET IsEnabled = 1
WHERE OrganizationId = (SELECT OrganizationId FROM dbo.SurveyMetaData WHERE SurveyId = @surveyId)
  AND IsEnabled = 0;", ("@surveyId", surveyId));
            Assert.That(rows, Is.EqualTo(1), "Could not re-enable the synthetic survey organization.");
        }
    }
}
