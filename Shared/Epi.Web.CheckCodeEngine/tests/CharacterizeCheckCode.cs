using System;
using System.Globalization;
using System.Text;
using System.Threading;
using System.Xml.Linq;
using Epi.Core.EnterInterpreter;

internal static class CharacterizeCheckCode
{
    private static void Contains(string actual, string expected, string scenario)
    {
        if (!actual.Contains(expected))
        {
            throw new Exception(scenario + ": expected " + expected + "\nActual:\n" + actual);
        }
    }

    private static int Main(string[] args)
    {
        try
        {
            if (args.Length != 1 || (args[0] != "WebEnter" && args[0] != "WebSurvey"))
                throw new ArgumentException("Expected WebEnter or WebSurvey.");

            foreach (string culture in new[] { "en-US", "fr-FR" })
                Run(args[0], culture);
            return 0;
        }
        catch (Exception error)
        {
            Console.Error.WriteLine(error);
            return 1;
        }
    }

    private static void Run(string product, string culture)
    {
        Thread.CurrentThread.CurrentCulture = CultureInfo.GetCultureInfo(culture);
        var parser = new EpiInterpreterParser(EpiInterpreterParser.GetEnterCompiledGrammarTable());
        var context = (Rule_Context)parser.Context;
        var template = XDocument.Parse(
            "<Template><Field Name='Trigger' FieldTypeId='1'/><Field Name='Result' FieldTypeId='1'/>" +
            "<Field Name='DateField' FieldTypeId='7'/><Field Name='NumberField' FieldTypeId='5'/>" +
            "<Field Name='Upper' FieldTypeId='3'/><Field Name='Cmd' FieldTypeId='13'/>" +
            "<Field Name='Mirror' FieldTypeId='15'/><Field Name='Multiline' FieldTypeId='4'/>" +
            "<Field Name='Plain' FieldTypeId='1'/></Template>");
        var response = XDocument.Parse(
            "<Responses><ResponseDetail QuestionName='Multiline'>a&quot;b&#10;c</ResponseDetail>" +
            "<ResponseDetail QuestionName='Plain'>a&quot;b&#10;c</ResponseDetail>" +
            "<ResponseDetail QuestionName='NumberField'>12.5</ResponseDetail></Responses>");
        context.LoadTemplate(template, response);

        var variables = new StringBuilder();
        context.GetVariableJavaScript(variables);
        string definitions = variables.ToString();
        Contains(definitions, "cce_Context.define(\"NumberField\", \"numeric\", \"datasource\", \"\", new Number(12.5));", product + " numeric definition");

        if (product == "WebEnter")
        {
            if (definitions.Contains("cce_Context.define(\"Upper\","))
                throw new Exception("Web Enter must omit type 3 from variable definitions.");
            Contains(definitions, "cce_Context.define(\"Multiline\", \"multiline\", \"datasource\", \"\", \"a\"b c\");", "Web Enter quote/newline behavior");
            Contains(definitions, "cce_Context.define(\"Plain\", \"textbox\", \"datasource\", \"\", \"a\"b\nc\");", "Web Enter textbox quote/newline behavior");
        }
        else
        {
            Contains(definitions, "cce_Context.define(\"Upper\", \"textbox\", \"datasource\", \"\", \"\");", "Web Survey type 3");
            Contains(definitions, "cce_Context.define(\"Cmd\", \"commandbutton\", \"datasource\", \"\", \"\");", "Web Survey command");
            Contains(definitions, "cce_Context.define(\"Mirror\", \"mirrorfield\", \"datasource\", \"\", \"\");", "Web Survey mirror");
            Contains(definitions, "cce_Context.define(\"Multiline\", \"multiline\", \"datasource\", \"\", \"a'b c\");", "Web Survey quote/newline behavior");
            Contains(definitions, "cce_Context.define(\"Plain\", \"textbox\", \"datasource\", \"\", \"a'b c\");", "Web Survey textbox quote/newline behavior");
        }

        parser.Execute("Field Trigger\nAfter\nASSIGN Result = \"hello\"\n" +
            "ASSIGN DateField = SYSTEMDATE\nASSIGN NumberField = 12.5\n" +
            "ASSIGN Trigger.COLOR = \"0xFF0000\"\nEnd-After\nEnd-Field\n");
        var rule = (EnterRule)context.GetCommand("level=field&event=after&identifier=Trigger");
        if (rule == null) throw new Exception(product + " did not generate the field-after rule.");
        var code = new StringBuilder();
        rule.ToJavaScript(code);
        string javascript = code.ToString();

        if (product == "WebEnter")
        {
            Contains(javascript, "cce_Context.setValue('datefield', CCE_SystemDate());", product + " system date");
            Contains(javascript, "cce_Context.setValue('numberfield', new Number(12.5).valueOf());", product + " numeric assignment");
            Contains(javascript, "$('#mvcdynamicfield_trigger_fieldWrapper').css('background-color','#FF0000');", product + " COLOR");
        }
        else
        {
            string dateFormat = culture == "en-US" ? "M/d/yyyy" : "dd/MM/yyyy";
            string separator = culture == "en-US" ? "." : ",";
            Contains(javascript, "CCE_SystemDate('" + dateFormat.ToLowerInvariant() + "')", product + " system date");
            Contains(javascript, "new Number(12.5).valueOf(), '" + dateFormat + "', '" + separator + "');", product + " numeric assignment");
            Contains(javascript, "cce_Context.setValue('color', \"0xFF0000\", '" + dateFormat + "', '" + separator + "');", product + " COLOR");
        }
        Console.WriteLine("PASS: " + product + " code generation (" + culture + ")");
    }
}
