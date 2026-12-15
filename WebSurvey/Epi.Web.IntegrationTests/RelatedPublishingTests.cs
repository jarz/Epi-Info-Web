using System;
using Epi.Web.Common.Message;
using Epi.Web.IntegrationTests.Database;
using Epi.Web.IntegrationTests.Hosting;
using Epi.Web.IntegrationTests.Publishing;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests
{
    /// <summary>Related-survey publishing and republishing through every ManagerService version.</summary>
    [TestFixture]
    public sealed class RelatedPublishingTests : HostedTestBase
    {
        [Test]
        public void Publish_PersistsIdsTemplatesOrganizationAndRelationship([Values(1, 2, 3, 4)] int version)
        {
            int surveysBefore = Db.SurveyCount();
            int responsesBefore = Db.ResponseCount();

            PublishRequest request = RelatedRequests.Publish(Hosted, version, RelatedTemplate.Hierarchy());
            PublishResponse response = Manager(version).Publish(request);

            Guid rootId = PublishAssert.PublishedView(response, 1, 2, "Related publish");
            Guid childId = PublishAssert.PublishedView(response, 2, 2, "Related publish");
            Assert.That(childId, Is.Not.EqualTo(rootId));
            Assert.That(response.PublishInfo.URL, Does.EndWith(rootId.ToString("D")).IgnoreCase);
            Assert.That(Db.SurveyCount(), Is.EqualTo(surveysBefore + 2), "Related publish must create exactly two surveys.");
            Assert.That(Db.ResponseCount(), Is.EqualTo(responsesBefore), "Related publish must not create responses.");

            int persisted = Db.Scalar<int>(@"
SELECT COUNT(*)
FROM dbo.SurveyMetaData parent
JOIN dbo.SurveyMetaData child ON child.ParentId = parent.SurveyId AND child.OrganizationId = parent.OrganizationId
JOIN dbo.SurveyMetaData seed ON seed.SurveyId = @seedId AND seed.OrganizationId = parent.OrganizationId
WHERE parent.SurveyId = @rootId AND parent.ParentId IS NULL AND parent.ViewId = 1
  AND parent.SurveyName = @surveyName AND parent.UserPublishKey = @publisherKey
  AND parent.TemplateXML.exist('/Template/Project/View[@ViewId=""1""]/Page/Field[@Name=""ChildRecords"" and @RelatedViewId=""2""]') = 1
  AND child.SurveyId = @childId AND child.ViewId = 2 AND child.SurveyName = 'SyntheticChild'
  AND child.UserPublishKey = @publisherKey
  AND child.TemplateXML.exist('/Template/Project/View[@ViewId=""2""]/Page/Field[@Name=""ChildQuestion""]') = 1
  AND EXISTS (SELECT 1 FROM dbo.SourceTables WHERE FormId = @rootId
              AND SourceTableName = 'SyntheticPublicationSource'
              AND SourceTableXml.exist('/SourceTable/Item[@SyntheticPublicationSource=""synthetic""]') = 1)
  AND (SELECT COUNT(*) FROM dbo.SurveyMetaData WHERE ParentId = @rootId) = 1;",
                ("@seedId", Guid.Parse(Hosted.SeedSurveyId)), ("@rootId", rootId), ("@childId", childId),
                ("@surveyName", "Synthetic fresh related V" + version), ("@publisherKey", Guid.Parse(Hosted.PublisherKey)));
            Assert.That(persisted, Is.EqualTo(1), "The persisted related hierarchy does not match the published one.");
        }

        [Test]
        public void Republish_PreservesHierarchyAndResponses([Values(1, 2, 3, 4)] int version)
        {
            RelatedHierarchy hierarchy = RelatedHierarchy.Publish(Hosted);
            SingleViewSurveys.InsertResponse(Db, hierarchy.RootId);
            string responsesBefore = Db.Snapshot().Responses;
            int surveysBefore = Db.SurveyCount();

            PublishResponse response = Manager(version).RePublish(
                RelatedRequests.Republish(Hosted, hierarchy.RootId, version, RelatedTemplate.Hierarchy()));

            PublishAssert.Republished(response, hierarchy.RootId, "Same-organization related republish");
            Assert.That(Db.Snapshot().Responses, Is.EqualTo(responsesBefore), "Republish must not change responses.");
            Assert.That(Db.SurveyCount(), Is.EqualTo(surveysBefore), "Republish must not add surveys.");
            int preserved = Db.Scalar<int>(@"
SELECT COUNT(*) FROM dbo.SurveyMetaData parent
JOIN dbo.SurveyMetaData child ON child.ParentId = parent.SurveyId AND child.OrganizationId = parent.OrganizationId
WHERE parent.SurveyId = @parentId AND child.SurveyId = @childId
  AND parent.SurveyName = @surveyName
  AND parent.IntroductionText = @introduction
  AND child.IntroductionText = @introduction;",
                ("@parentId", hierarchy.RootId), ("@childId", hierarchy.ChildId),
                ("@surveyName", RelatedRequests.RepublishedName(version)),
                ("@introduction", RelatedRequests.RepublishedIntroduction(version)));
            Assert.That(preserved, Is.EqualTo(1), "Republish did not update the hierarchy in place.");
        }

        [Test]
        public void Republish_AddingChild_AddsOneSurveyAndKeepsItsIdOnRepeat([Values(1, 4)] int version)
        {
            RelatedHierarchy hierarchy = RelatedHierarchy.Publish(Hosted);
            SingleViewSurveys.InsertResponse(Db, hierarchy.RootId);
            string responsesBefore = Db.Snapshot().Responses;
            int surveysBefore = Db.SurveyCount();
            RelatedTemplate expanded = RelatedTemplate.Hierarchy().WithNewChild();

            Republish(version, hierarchy, expanded);
            Guid newChildId = FindChild(hierarchy.RootId, 3);
            Republish(version, hierarchy, expanded);

            Assert.That(FindChild(hierarchy.RootId, 3), Is.EqualTo(newChildId), "A repeated republish must keep the new child's ID.");
            Assert.That(Db.SurveyCount(), Is.EqualTo(surveysBefore + 1), "Exactly one survey must be added.");
            Assert.That(Db.Snapshot().Responses, Is.EqualTo(responsesBefore), "Existing responses must be preserved.");
            AssertChildStructure(newChildId, 3, RelatedTemplate.NewChildViewName, hierarchy.RootId, version);
        }

        [Test]
        public void Republish_AddedChildKeepsItsIdAcrossManagerServiceVersions()
        {
            RelatedHierarchy hierarchy = RelatedHierarchy.Publish(Hosted);
            RelatedTemplate expanded = RelatedTemplate.Hierarchy().WithNewChild();

            Republish(1, hierarchy, expanded);
            Guid newChildId = FindChild(hierarchy.RootId, 3);
            Republish(4, hierarchy, expanded);

            Assert.That(FindChild(hierarchy.RootId, 3), Is.EqualTo(newChildId));
        }

        [Test]
        public void Republish_AddingGrandchild_AddsItUnderTheChildAndKeepsItsIdOnRepeat([Values(2, 3)] int version)
        {
            RelatedHierarchy hierarchy = RelatedHierarchy.Publish(Hosted);
            SingleViewSurveys.InsertResponse(Db, hierarchy.RootId);
            string responsesBefore = Db.Snapshot().Responses;
            int surveysBefore = Db.SurveyCount();
            RelatedTemplate nested = RelatedTemplate.Hierarchy().WithNewChild().WithGrandchild();

            Republish(version, hierarchy, nested);
            Guid grandchildId = FindChild(hierarchy.ChildId, 4);
            Republish(version, hierarchy, nested);

            Assert.That(FindChild(hierarchy.ChildId, 4), Is.EqualTo(grandchildId), "A repeated republish must keep the grandchild's ID.");
            Assert.That(Db.SurveyCount(), Is.EqualTo(surveysBefore + 2), "Exactly the new child and the grandchild must be added.");
            Assert.That(Db.Snapshot().Responses, Is.EqualTo(responsesBefore), "Existing responses must be preserved.");
            AssertChildStructure(grandchildId, 4, RelatedTemplate.GrandchildViewName, hierarchy.ChildId, version);
        }

        private void Republish(int version, RelatedHierarchy hierarchy, RelatedTemplate template)
        {
            PublishResponse response = Manager(version).RePublish(RelatedRequests.Republish(Hosted, hierarchy.RootId, version, template));
            PublishAssert.Republished(response, hierarchy.RootId, "ManagerService V" + version + " related republish");
        }

        private Guid FindChild(Guid parentId, int viewId)
        {
            var rows = Db.Rows("SELECT SurveyId FROM dbo.SurveyMetaData WHERE ParentId = @parentId AND ViewId = @viewId;",
                ("@parentId", parentId), ("@viewId", viewId));
            Assert.That(rows.Count, Is.EqualTo(1), "Expected exactly one view " + viewId + " child under " + parentId + ".");
            return (Guid)rows[0][0];
        }

        private void AssertChildStructure(Guid childId, int viewId, string name, Guid parentId, int version)
        {
            int matches = Db.Scalar<int>(@"
SELECT COUNT(*) FROM dbo.SurveyMetaData child
JOIN dbo.SurveyMetaData parent ON parent.SurveyId = child.ParentId AND parent.OrganizationId = child.OrganizationId
WHERE child.SurveyId = @childId AND child.ViewId = @viewId AND child.SurveyName = @name
  AND child.ParentId = @parentId AND child.IntroductionText = @introduction
  AND child.TemplateXML.exist('/Template/Project/View/Page/Field[@Name=""ChildQuestion""]') = 1
  AND NOT EXISTS (SELECT 1 FROM dbo.SurveyResponse WHERE SurveyId = child.SurveyId);",
                ("@childId", childId), ("@viewId", viewId), ("@name", name), ("@parentId", parentId),
                ("@introduction", RelatedRequests.RepublishedIntroduction(version)));
            Assert.That(matches, Is.EqualTo(1), "The added " + name + " survey was not persisted as expected.");
        }
    }
}
