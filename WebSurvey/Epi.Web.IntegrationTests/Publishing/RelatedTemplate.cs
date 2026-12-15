using System.Linq;
using System.Xml.Linq;

namespace Epi.Web.IntegrationTests.Publishing
{
    public enum InvalidRelatedTemplate
    {
        MissingChildName,
        MissingRelatedView,
        DuplicateView,
        MissingRoot,
        MissingFieldType,
        ViewIdZero,
        ViewIdNegative
    }

    /// <summary>Builds the synthetic parent/child survey template and its invalid or expanded variants.</summary>
    internal sealed class RelatedTemplate
    {
        public const string SourceTableName = "SyntheticPublicationSource";
        public const string ChildViewName = "SyntheticChild";
        public const string NewChildViewName = "SyntheticNewChild";
        public const string GrandchildViewName = "SyntheticGrandchild";

        private readonly XDocument document;

        private RelatedTemplate(XDocument document)
        {
            this.document = document;
        }

        public string Xml
        {
            get { return document.ToString(SaveOptions.DisableFormatting); }
        }

        /// <summary>A root view with one related child view and a legacy source table.</summary>
        public static RelatedTemplate Hierarchy()
        {
            var root = new XElement("Template",
                new XElement("Project",
                    new XElement("View",
                        new XAttribute("ViewId", 1), new XAttribute("Name", "SyntheticParent"),
                        new XElement("Page",
                            new XAttribute("PageId", 1), new XAttribute("ViewId", 1), new XAttribute("Name", "Synthetic parent page"),
                            Field("Question1", 1), RelateField("ChildRecords", 2))),
                    ChildView(2, ChildViewName)),
                new XElement("SourceTable",
                    new XAttribute("TableName", SourceTableName),
                    new XElement("Item", new XAttribute(SourceTableName, "synthetic"))));
            return new RelatedTemplate(new XDocument(root));
        }

        public static RelatedTemplate Invalid(InvalidRelatedTemplate kind)
        {
            RelatedTemplate template = Hierarchy();
            switch (kind)
            {
                case InvalidRelatedTemplate.MissingChildName: return template.WithChildName("");
                case InvalidRelatedTemplate.MissingRelatedView: return template.WithMissingRelatedView();
                case InvalidRelatedTemplate.DuplicateView: return template.WithDuplicateView();
                case InvalidRelatedTemplate.MissingRoot: return template.WithMissingRoot();
                case InvalidRelatedTemplate.MissingFieldType: return template.WithoutChildFieldType();
                case InvalidRelatedTemplate.ViewIdZero: return template.WithChildViewId("0");
                default: return template.WithChildViewId("-1");
            }
        }

        public RelatedTemplate WithChildName(string name)
        {
            RelatedTemplate copy = Copy();
            copy.View("2").SetAttributeValue("Name", name);
            return copy;
        }

        public RelatedTemplate WithMissingRelatedView()
        {
            RelatedTemplate copy = Copy();
            copy.FieldIn("1", "ChildRecords").SetAttributeValue("RelatedViewId", "999");
            return copy;
        }

        public RelatedTemplate WithDuplicateView()
        {
            RelatedTemplate copy = Copy();
            copy.View("2").SetAttributeValue("ViewId", "1");
            return copy;
        }

        public RelatedTemplate WithMissingRoot()
        {
            RelatedTemplate copy = Copy();
            copy.View("1").SetAttributeValue("ViewId", "3");
            return copy;
        }

        public RelatedTemplate WithoutChildFieldType()
        {
            RelatedTemplate copy = Copy();
            copy.FieldIn("2", "ChildQuestion").SetAttributeValue("FieldTypeId", null);
            return copy;
        }

        public RelatedTemplate WithChildViewId(string viewId)
        {
            RelatedTemplate copy = Copy();
            foreach (XElement relate in copy.View("1").Descendants("Field").Where(f => (string)f.Attribute("RelatedViewId") == "2"))
                relate.SetAttributeValue("RelatedViewId", viewId);
            copy.View("2").SetAttributeValue("ViewId", viewId);
            return copy;
        }

        public RelatedTemplate WithSourceItem(string value)
        {
            RelatedTemplate copy = Copy();
            copy.document.Root.Element("SourceTable").Element("Item").SetAttributeValue(SourceTableName, value);
            return copy;
        }

        /// <summary>Adds a second child (view 3) related from the root.</summary>
        public RelatedTemplate WithNewChild()
        {
            RelatedTemplate copy = Copy();
            copy.View("1").Element("Page").Add(RelateField("NewChildRecords", 3));
            copy.document.Root.Element("Project").Add(ChildView(3, NewChildViewName));
            return copy;
        }

        /// <summary>Adds a grandchild (view 4) related from the first child.</summary>
        public RelatedTemplate WithGrandchild()
        {
            RelatedTemplate copy = Copy();
            copy.View("2").Element("Page").Add(RelateField("GrandchildRecords", 4));
            copy.document.Root.Element("Project").Add(ChildView(4, GrandchildViewName));
            return copy;
        }

        private RelatedTemplate Copy()
        {
            return new RelatedTemplate(new XDocument(document));
        }

        private XElement View(string viewId)
        {
            return document.Root.Element("Project").Elements("View").Single(v => (string)v.Attribute("ViewId") == viewId);
        }

        private XElement FieldIn(string viewId, string name)
        {
            return View(viewId).Descendants("Field").Single(f => (string)f.Attribute("Name") == name);
        }

        private static XElement Field(string name, int fieldTypeId)
        {
            return new XElement("Field",
                new XAttribute("Name", name), new XAttribute("FieldTypeId", fieldTypeId), new XAttribute("PageId", 1));
        }

        private static XElement RelateField(string name, int relatedViewId)
        {
            XElement field = Field(name, 20);
            field.Add(new XAttribute("RelatedViewId", relatedViewId));
            return field;
        }

        private static XElement ChildView(int viewId, string name)
        {
            return new XElement("View",
                new XAttribute("ViewId", viewId), new XAttribute("Name", name), new XAttribute("IsRelatedView", "True"),
                new XElement("Page",
                    new XAttribute("PageId", 1), new XAttribute("ViewId", viewId), new XAttribute("Name", "Synthetic child page"),
                    Field("ChildQuestion", 1)));
        }
    }
}
