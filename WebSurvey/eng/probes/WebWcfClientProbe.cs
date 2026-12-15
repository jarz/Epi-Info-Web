using System;
using System.Net;
using System.Net.Security;
using System.Security.Cryptography.X509Certificates;
using System.ServiceModel;
#if !WEB_ENTER
using System.ServiceModel.Channels;
using System.Collections.Generic;
using System.Linq;
using Epi.Web.Common.Message;
using Epi.Web.Common.Security;
using Epi.Web.WCF.SurveyService;
#endif
#if WEB_ENTER
using AuthenticatedClient = Epi.Web.MVC.DataServiceClient.AuthenticatedEWEDataServiceClient;
#else
using AuthenticatedClient = Epi.Web.MVC.DataServiceClient.AuthenticatedDataServiceClient;
#endif

internal static class WebWcfClientProbe
{
    private static int Main(string[] args)
    {
        int port;
#if WEB_ENTER
        if (args.Length != 4 || !int.TryParse(args[3], out port))
        {
            Console.Error.WriteLine("Expected a survey ID, response ID, certificate thumbprint, and port.");
            return 1;
        }
#else
        if ((args.Length != 7 && args.Length != 8 &&
             !(args.Length == 9 && (args[8] == "reject-republish" || args[8] == "disabled-republish" ||
                                    args[8] == "missing-republish" || args[8] == "foreign-republish" ||
                                    args[8] == "foreign-related-republish" || args[8] == "legacy-source-update")) &&
             !(args.Length == 10 && (args[8] == "related-republish" || args[8] == "mixed-related-republish" ||
                                    args[8] == "version-republish" || args[8] == "version-disabled-republish" ||
                                    args[8] == "version-missing-republish" || args[8] == "version-foreign-republish" ||
                                    args[8] == "version-foreign-related-republish")) &&
             !(args.Length == 10 && (args[7] == "related-publish" || args[7] == "related-publish-sql" ||
                                    args[7] == "related-publish-sql-db-failure" || args[7] == "related-publish-sql-source-failure" ||
                                    args[7] == "related-publish-invalid" ||
                                    args[7] == "related-publish-missing-name" || args[7] == "related-publish-missing-child-name" ||
                                    args[7] == "related-publish-missing-view" || args[7] == "related-publish-duplicate-view" ||
                                    args[7] == "related-publish-missing-root" || args[7] == "related-publish-missing-field-type" ||
                                    args[7] == "related-publish-invalid-view-id" || args[7] == "related-publish-db-failure" ||
                                    args[7] == "related-publish-source-failure" || args[7] == "related-publish-parent-failure" ||
                                    args[7] == "related-publish-sql-parent-failure" ||
                                    args[7] == "related-publish-no-entity-enlist" || args[7] == "related-publish-no-ado-enlist")) &&
             !(args.Length == 11 && (args[8] == "related-republish" || args[8] == "related-republish-sql" ||
                                    args[8] == "related-republish-sql-db-failure" || args[8] == "related-republish-sql-source-failure" ||
                                    args[8] == "mixed-related-republish" ||
                                    args[8] == "related-republish-invalid-child" || args[8] == "related-republish-invalid-structure" ||
                                    args[8] == "related-republish-db-failure" || args[8] == "related-republish-source-failure" ||
                                    args[8] == "related-republish-parent-failure" || args[8] == "related-republish-sql-parent-failure" ||
                                    args[8] == "related-republish-no-entity-enlist" || args[8] == "related-republish-no-ado-enlist"))) ||
            !int.TryParse(args[3], out port))
        {
            Console.Error.WriteLine("Expected survey/response IDs, certificate thumbprint, port, organization/publisher keys, admin key, and optional republish ID, mode and template.");
            return 1;
        }
#endif

        string key = Environment.GetEnvironmentVariable("EPI_SYNTHETIC_WCF_KEY");
        if (string.IsNullOrEmpty(key))
        {
            Console.Error.WriteLine("The synthetic WCF key is missing.");
            return 1;
        }

        string thumbprint = args[2];
        ServicePointManager.ServerCertificateValidationCallback =
            delegate(object sender, X509Certificate certificate, X509Chain chain, SslPolicyErrors errors)
            {
                var request = sender as HttpWebRequest;
                return request != null && request.RequestUri.Host == "localhost" &&
                    request.RequestUri.Port == port && certificate != null &&
                    string.Equals(certificate.GetCertHashString(), thumbprint, StringComparison.OrdinalIgnoreCase);
            };

        try
        {
#if !WEB_ENTER
            if (args.Length >= 8)
            {
                if (args.Length == 9 && args[8] == "legacy-source-update")
                {
                    VerifyLegacySourceUpdate(key, args[7]);
                    return 0;
                }
                if (args.Length == 10 && (args[7] == "related-publish" || args[7] == "related-publish-sql" ||
                                          args[7] == "related-publish-sql-db-failure" || args[7] == "related-publish-sql-source-failure" ||
                                          args[7] == "related-publish-invalid" ||
                                          args[7] == "related-publish-missing-name" || args[7] == "related-publish-missing-child-name" ||
                                          args[7] == "related-publish-missing-view" || args[7] == "related-publish-duplicate-view" ||
                                          args[7] == "related-publish-missing-root" || args[7] == "related-publish-missing-field-type" ||
                                          args[7] == "related-publish-invalid-view-id" || args[7] == "related-publish-db-failure" ||
                                          args[7] == "related-publish-source-failure" || args[7] == "related-publish-parent-failure" ||
                                          args[7] == "related-publish-sql-parent-failure" ||
                                          args[7] == "related-publish-no-entity-enlist" || args[7] == "related-publish-no-ado-enlist"))
                {
                    switch (args[9])
                    {
                        case "1":
                            VerifyRelatedPublish<IManagerService>("SurveyManagerService.svc", "V1", port, key, args[4], args[5], args[8], args[7]);
                            break;
                        case "2":
                            VerifyRelatedPublish<IManagerServiceV2>("SurveyManagerServicev2.svc", "V2", port, key, args[4], args[5], args[8], args[7]);
                            break;
                        case "3":
                            VerifyRelatedPublish<IManagerServiceV3>("SurveyManagerServiceV3.svc", "V3", port, key, args[4], args[5], args[8], args[7]);
                            break;
                        case "4":
                            VerifyRelatedPublish<IManagerServiceV4>("SurveyManagerServiceV4.svc", "V4", port, key, args[4], args[5], args[8], args[7]);
                            break;
                        default:
                            throw new ArgumentException("Expected ManagerService version 1, 2, 3 or 4.");
                    }
                    return 0;
                }
                if (args.Length == 11)
                {
                    switch (args[10])
                    {
                        case "1":
                            VerifyRelatedRepublish<IManagerService>("SurveyManagerService.svc", "V1", port, key, args[4], args[5], args[7], args[8], args[9]);
                            break;
                        case "2":
                            VerifyRelatedRepublish<IManagerServiceV2>("SurveyManagerServicev2.svc", "V2", port, key, args[4], args[5], args[7], args[8], args[9]);
                            break;
                        case "3":
                            VerifyRelatedRepublish<IManagerServiceV3>("SurveyManagerServiceV3.svc", "V3", port, key, args[4], args[5], args[7], args[8], args[9]);
                            break;
                        case "4":
                            VerifyRelatedRepublish<IManagerServiceV4>("SurveyManagerServiceV4.svc", "V4", port, key, args[4], args[5], args[7], args[8], args[9]);
                            break;
                        default:
                            throw new ArgumentException("Expected ManagerService version 1, 2, 3 or 4.");
                    }
                    return 0;
                }
                if (args.Length == 10)
                {
                    if (args[8].StartsWith("version-", StringComparison.Ordinal))
                    {
                        string rejectionMode = args[8] == "version-republish" ? null : args[8].Substring("version-".Length);
                        switch (args[9])
                        {
                            case "2":
                                VerifyRepublishSurvey<IManagerServiceV2>("SurveyManagerServicev2.svc", "V2", port, key, args[4], args[5], args[7], rejectionMode);
                                break;
                            case "3":
                                VerifyRepublishSurvey<IManagerServiceV3>("SurveyManagerServiceV3.svc", "V3", port, key, args[4], args[5], args[7], rejectionMode);
                                break;
                            case "4":
                                VerifyRepublishSurvey<IManagerServiceV4>("SurveyManagerServiceV4.svc", "V4", port, key, args[4], args[5], args[7], rejectionMode);
                                break;
                            default:
                                throw new ArgumentException("Expected ManagerService version 2, 3 or 4.");
                        }
                        return 0;
                    }
                    VerifyRelatedRepublish<IManagerService>("SurveyManagerService.svc", "V1", port, key, args[4], args[5], args[7], args[8], args[9]);
                    return 0;
                }
                VerifyRepublishSurvey<IManagerService>("SurveyManagerService.svc", "V1", port, key, args[4], args[5], args[7], args.Length == 9 ? args[8] : null);
                return 0;
            }
#endif
            var client = new AuthenticatedClient("SyntheticDataService", key);
            try
            {
                if (!client.HasResponse(args[0], args[1]))
                    throw new InvalidOperationException("The seeded response was not found.");
                if (client.HasResponse(args[0], Guid.NewGuid().ToString()))
                    throw new InvalidOperationException("An unknown response was reported as present.");
#if !WEB_ENTER
                VerifyDataServiceSurveyAnswer(client, args[1], args[5]);
#endif
                client.Close();
            }
            finally
            {
                if (client.State != CommunicationState.Closed) client.Abort();
            }
            Console.WriteLine("PASS: authenticated client reads seeded and missing responses through HTTPS WCF");

            var wrongKey = (key[0] == '0' ? "1" : "0") + key.Substring(1);
            var invalid = new AuthenticatedClient("SyntheticDataService", wrongKey);
            try
            {
                try
                {
                    invalid.HasResponse(args[0], args[1]);
                    throw new InvalidOperationException("An incorrect key was accepted.");
                }
                catch (FaultException ex)
                {
                    if (!ex.Message.Contains("Access denied.")) throw;
                }
            }
            finally
            {
                invalid.Abort();
            }
            Console.WriteLine("PASS: hosted WCF rejects the configured client with an incorrect key");

#if !WEB_ENTER
            VerifyManagerService<IManagerService>("SurveyManagerService.svc", port, key,
                service => service.GetOrganizationNames(new OrganizationRequest()));
            VerifyManagerService<IManagerServiceV2>("SurveyManagerServicev2.svc", port, key,
                service => service.GetOrganizationNames(new OrganizationRequest()));
            VerifyManagerService<IManagerServiceV3>("SurveyManagerServiceV3.svc", port, key,
                service => service.GetOrganizationNames(new OrganizationRequest()));
            VerifyManagerService<IManagerServiceV4>("SurveyManagerServiceV4.svc", port, key,
                service => service.GetOrganizationNames(new OrganizationRequest()));
            VerifySurveyInfo<IManagerService>("SurveyManagerService.svc", port, key, args[0], args[4], args[5]);
            VerifySurveyInfo<IManagerServiceV2>("SurveyManagerServicev2.svc", port, key, args[0], args[4], args[5]);
            VerifySurveyInfo<IManagerServiceV3>("SurveyManagerServiceV3.svc", port, key, args[0], args[4], args[5]);
            VerifySurveyInfo<IManagerServiceV4>("SurveyManagerServiceV4.svc", port, key, args[0], args[4], args[5]);
            VerifySurveyAnswer<IManagerService>("SurveyManagerService.svc", port, key, args[0], args[1], args[4], args[5]);
            VerifySurveyAnswer<IManagerServiceV2>("SurveyManagerServicev2.svc", port, key, args[0], args[1], args[4], args[5]);
            VerifySurveyAnswer<IManagerServiceV3>("SurveyManagerServiceV3.svc", port, key, args[0], args[1], args[4], args[5]);
            VerifySurveyAnswer<IManagerServiceV4>("SurveyManagerServiceV4.svc", port, key, args[0], args[1], args[4], args[5]);
            VerifyOrganizationInfo(port, key, args[6]);
            VerifySurveyControls<IManagerServiceV2>("SurveyManagerServicev2.svc", port, key, args[0]);
            VerifySurveyControls<IManagerServiceV3>("SurveyManagerServiceV3.svc", port, key, args[0]);
            VerifyV4OrganizationOperations(port, key, args[0], args[4]);
            VerifyPublishSurvey(port, key, args[4], args[5]);
#endif
            return 0;
        }
#if !WEB_ENTER
        catch (FaultException<Epi.Web.Common.Exception.CustomFaultException> ex)
        {
            Console.Error.WriteLine("ManagerService fault: " + ex.Detail.CustomMessage);
            return 1;
        }
#endif
        catch (Exception ex)
        {
            Console.Error.WriteLine(ex);
            return 1;
        }
    }

#if !WEB_ENTER
    private static void VerifyPublishSurvey(int port, string sharedKey, string organizationKey, string publisherKey)
    {
        var binding = new BasicHttpBinding(BasicHttpSecurityMode.Transport);
        var endpoint = new EndpointAddress("https://localhost:" + port + "/mvc/SurveyManagerService.svc");
        var request = CreatePublishRequest(organizationKey, publisherKey);
        request.SurveyInfo.SurveyName = "Synthetic rejected survey";
        request.SurveyInfo.OrganizationKey = Guid.NewGuid();
        PublishResponse rejected = InvokeManager<IManagerService, PublishResponse>(
            binding, endpoint, sharedKey, service => service.PublishSurvey(request));
        if (rejected == null || rejected.PublishInfo == null || rejected.PublishInfo.IsPulished ||
            rejected.PublishInfo.StatusText != "Organization Key is invalid.")
            throw new InvalidOperationException("Publishing with an unknown organization did not return the expected rejection.");

        request.SurveyInfo.SurveyName = "Synthetic published survey";
        request.SurveyInfo.OrganizationKey = Guid.Parse(organizationKey);
        PublishResponse published = InvokeManager<IManagerService, PublishResponse>(
            binding, endpoint, sharedKey, service => service.PublishSurvey(request));
        string publishedId;
        Guid surveyId;
        if (published == null || published.PublishInfo == null || !published.PublishInfo.IsPulished ||
            published.PublishInfo.ViewIdAndFormIdList == null ||
            published.PublishInfo.ViewIdAndFormIdList.Count != 1 ||
            !published.PublishInfo.ViewIdAndFormIdList.TryGetValue(71, out publishedId) ||
            !Guid.TryParse(publishedId, out surveyId) || surveyId == Guid.Empty ||
            string.IsNullOrEmpty(published.PublishInfo.URL) ||
            !published.PublishInfo.URL.EndsWith(publishedId, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("Publishing did not return a valid survey ID and URL.");

        Console.WriteLine("PASS: hosted ManagerService V1 publishes a synthetic survey and rejects an unknown organization");
        Console.WriteLine("PUBLISHED_SURVEY_ID=" + surveyId.ToString("D"));
    }

    private static PublishRequest CreatePublishRequest(string organizationKey, string publisherKey)
    {
        var request = new PublishRequest();
        request.SurveyInfo.SurveyName = "Synthetic published survey";
        request.SurveyInfo.SurveyNumber = "synthetic-publish";
        request.SurveyInfo.SurveyType = 1;
        request.SurveyInfo.OrganizationName = "Synthetic organization";
        request.SurveyInfo.DepartmentName = "Synthetic department";
        request.SurveyInfo.IntroductionText = "Synthetic introduction";
        request.SurveyInfo.ExitText = "Synthetic exit";
        request.SurveyInfo.XML = "<Template><Project><View ViewId=\"71\" Name=\"PublishProbe\"><Page PageId=\"1\"><Field Name=\"PublishQuestion\" FieldTypeId=\"1\" PageId=\"1\" /></Page></View></Project></Template>";
        request.SurveyInfo.OrganizationKey = Guid.Parse(organizationKey);
        request.SurveyInfo.UserPublishKey = Guid.Parse(publisherKey);
        request.SurveyInfo.StartDate = new DateTime(2026, 1, 2);
        request.SurveyInfo.ClosingDate = new DateTime(2027, 1, 2);
        request.SurveyInfo.IsDraftMode = true;
        request.SurveyInfo.ViewId = 71;
        return request;
    }

    private static void VerifyRelatedPublish<TContract>(
        string servicePath, string version, int port, string sharedKey,
        string organizationKey, string publisherKey, string templatePath, string mode)
        where TContract : class, IManagerService
    {
        var binding = new BasicHttpBinding(BasicHttpSecurityMode.Transport);
        var endpoint = new EndpointAddress("https://localhost:" + port + ManagerApplication(mode) + servicePath);
        var request = CreatePublishRequest(organizationKey, publisherKey);
        request.SurveyInfo.SurveyName = "Synthetic fresh related " + version;
        request.SurveyInfo.XML = System.IO.File.ReadAllText(templatePath);
        if (mode.StartsWith("related-publish-sql", StringComparison.Ordinal))
        {
            request.SurveyInfo.IsSqlProject = true;
            request.SurveyInfo.DBConnectionString = "Data Source=synthetic.invalid;Initial Catalog=SyntheticPublished;Integrated Security=True";
        }
        if (mode == "related-publish-invalid")
            request.SurveyInfo.OrganizationKey = Guid.NewGuid();
        else if (mode == "related-publish-missing-name")
            request.SurveyInfo.SurveyName = "";
        if (mode.EndsWith("-no-entity-enlist") || mode.EndsWith("-no-ado-enlist"))
        {
            VerifyEnlistmentFailure(() => InvokeManager<TContract, PublishResponse>(
                binding, endpoint, sharedKey, service => service.PublishSurvey(request)));
            return;
        }
        if (mode.EndsWith("-source-failure", StringComparison.Ordinal))
        {
            VerifyInjectedFailure(() => InvokeManager<TContract, PublishResponse>(
                binding, endpoint, sharedKey, service => service.PublishSurvey(request)), "Synthetic source write failure");
            return;
        }
        if (mode.EndsWith("-parent-failure", StringComparison.Ordinal))
        {
            VerifyInjectedFailure(() => InvokeManager<TContract, PublishResponse>(
                binding, endpoint, sharedKey, service => service.PublishSurvey(request)), "An error occurred while updating the entries.");
            return;
        }
        var result = InvokeManager<TContract, PublishResponse>(
            binding, endpoint, sharedKey, service => service.PublishSurvey(request));
        if (mode != "related-publish" && mode != "related-publish-sql")
        {
            string expectedStatus = mode == "related-publish-invalid"
                ? "Organization Key is invalid."
                : mode.EndsWith("-db-failure", StringComparison.Ordinal)
                    ? "An Error has occurred while publishing your survey."
                : mode == "related-publish-missing-view" || mode == "related-publish-duplicate-view" ||
                  mode == "related-publish-missing-root" || mode == "related-publish-missing-field-type" ||
                  mode == "related-publish-invalid-view-id"
                    ? "Survey template contains invalid related views."
                    : "One or more survey required fields are missing values.";
            if (result == null || result.PublishInfo == null || result.PublishInfo.IsPulished ||
                result.PublishInfo.StatusText != expectedStatus)
                throw new InvalidOperationException("Related publishing did not return the expected rejection for " + mode + ".");
            Console.WriteLine("PASS: hosted ManagerService " + version + " rejects " + mode);
            return;
        }
        string rootId;
        string childId;
        Guid rootGuid;
        Guid childGuid;
        if (result == null || result.PublishInfo == null || !result.PublishInfo.IsPulished ||
            result.PublishInfo.ViewIdAndFormIdList == null || result.PublishInfo.ViewIdAndFormIdList.Count != 2 ||
            !result.PublishInfo.ViewIdAndFormIdList.TryGetValue(1, out rootId) ||
            !result.PublishInfo.ViewIdAndFormIdList.TryGetValue(2, out childId) ||
            !Guid.TryParse(rootId, out rootGuid) || rootGuid == Guid.Empty ||
            !Guid.TryParse(childId, out childGuid) || childGuid == Guid.Empty || childGuid == rootGuid ||
            string.IsNullOrEmpty(result.PublishInfo.URL) ||
            !result.PublishInfo.URL.EndsWith(rootId, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("Related publishing did not return distinct root and child IDs and the root URL.");
        Console.WriteLine("PASS: hosted ManagerService " + version + " publishes a related hierarchy");
        Console.WriteLine("RELATED_ROOT_ID=" + rootGuid.ToString("D"));
        Console.WriteLine("RELATED_CHILD_ID=" + childGuid.ToString("D"));
    }

    private static void VerifyRepublishSurvey<TContract>(
        string servicePath, string version,
        int port, string sharedKey, string organizationKey, string publisherKey, string publishedId,
        string rejectionMode)
        where TContract : class, IManagerService
    {
        var binding = new BasicHttpBinding(BasicHttpSecurityMode.Transport);
        var endpoint = new EndpointAddress("https://localhost:" + port + "/mvc/" + servicePath);
        var request = CreatePublishRequest(organizationKey, publisherKey);
        request.SurveyInfo.SurveyId = publishedId;
        string suffix = version == "V1" ? "" : " " + version;
        request.SurveyInfo.SurveyName = "Synthetic republished survey" + suffix;
        request.SurveyInfo.IntroductionText = "Updated synthetic introduction" + suffix;
        request.SurveyInfo.XML = "<Template><Project><View ViewId=\"71\" Name=\"PublishProbe\"><Page PageId=\"1\"><Field Name=\"PublishQuestion\" FieldTypeId=\"1\" PageId=\"1\" /><Field Name=\"NewQuestion" + (version == "V1" ? "" : version) + "\" FieldTypeId=\"1\" PageId=\"1\" /></Page></View></Project></Template>";
        if (rejectionMode != null)
        {
            if (rejectionMode == "reject-republish")
                request.SurveyInfo.OrganizationKey = Guid.NewGuid();
            else if (rejectionMode.StartsWith("foreign-", StringComparison.Ordinal))
            {
                var validation = new OrganizationRequest();
                validation.Organization.OrganizationKey = organizationKey;
                var validationEndpoint = new EndpointAddress("https://localhost:" + port + "/mvc/SurveyManagerServiceV4.svc");
                if (!InvokeManager<IManagerServiceV4, bool>(
                    binding, validationEndpoint, sharedKey, service => service.ValidateOrganization(validation)))
                    throw new InvalidOperationException("The other synthetic organization's key was not valid.");
            }
            request.SurveyInfo.SurveyName = "Synthetic rejected republish";
            request.SurveyInfo.IntroductionText = "Rejected introduction";
            request.SurveyInfo.XML = "<Template><Project><View ViewId=\"71\" Name=\"RejectedChange\"><Page PageId=\"1\" /></View></Project></Template>";
            if (rejectionMode == "foreign-related-republish")
                request.SurveyInfo.XML = "<Template><Project><View ViewId=\"71\" Name=\"RejectedChange\"><Page PageId=\"1\" /></View><View ViewId=\"72\" Name=\"RejectedChild\"><Page PageId=\"1\" /></View></Project></Template>";
        }
        PublishResponse result = InvokeManager<TContract, PublishResponse>(
            binding, endpoint, sharedKey, service => service.RePublishSurvey(request));
        if (rejectionMode != null)
        {
            if (result == null || result.PublishInfo == null || result.PublishInfo.IsPulished ||
                result.PublishInfo.StatusText != "Organization Key is invalid.")
                throw new InvalidOperationException("Republishing with an unauthorized organization or missing survey did not return the expected rejection.");
            Console.WriteLine("PASS: hosted ManagerService " + version + " rejects " + rejectionMode);
            return;
        }
        string returnedId;
        Guid returnedGuid;
        if (result == null || result.PublishInfo == null || !result.PublishInfo.IsPulished ||
            result.PublishInfo.ViewIdAndFormIdList == null ||
            result.PublishInfo.ViewIdAndFormIdList.Count != 1 ||
            !result.PublishInfo.ViewIdAndFormIdList.TryGetValue(71, out returnedId) ||
            !Guid.TryParse(returnedId, out returnedGuid) || returnedGuid != Guid.Parse(publishedId) ||
            string.IsNullOrEmpty(result.PublishInfo.URL) ||
            !result.PublishInfo.URL.EndsWith(returnedId, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("Republishing did not return the original survey ID and URL.");
        Console.WriteLine("PASS: hosted ManagerService " + version + " republishes the original survey ID");
    }

    private static void VerifyRelatedRepublish<TContract>(
        string servicePath, string version,
        int port, string sharedKey, string organizationKey, string publisherKey,
        string surveyId, string mode, string templatePath)
        where TContract : class, IManagerService
    {
        var binding = new BasicHttpBinding(BasicHttpSecurityMode.Transport);
        var endpoint = new EndpointAddress("https://localhost:" + port + ManagerApplication(mode) + servicePath);
        var request = CreatePublishRequest(organizationKey, publisherKey);
        request.SurveyInfo.SurveyId = surveyId;
        request.SurveyInfo.SurveyName = "Synthetic related republish " + version;
        request.SurveyInfo.IntroductionText = "Related republish verified " + version;
        request.SurveyInfo.XML = System.IO.File.ReadAllText(templatePath);
        if (mode.StartsWith("related-republish-sql", StringComparison.Ordinal))
        {
            request.SurveyInfo.IsSqlProject = true;
            request.SurveyInfo.DBConnectionString = mode.EndsWith("-db-failure", StringComparison.Ordinal)
                ? "Data Source=synthetic.invalid;Initial Catalog=SyntheticFailedRepublish;Integrated Security=True"
                : "Data Source=synthetic.invalid;Initial Catalog=SyntheticRepublished;Integrated Security=True";
        }
        if (mode.EndsWith("-no-entity-enlist") || mode.EndsWith("-no-ado-enlist"))
        {
            VerifyEnlistmentFailure(() => InvokeManager<TContract, PublishResponse>(
                binding, endpoint, sharedKey, service => service.RePublishSurvey(request)));
            return;
        }
        if (mode.EndsWith("-source-failure", StringComparison.Ordinal))
        {
            VerifyInjectedFailure(() => InvokeManager<TContract, PublishResponse>(
                binding, endpoint, sharedKey, service => service.RePublishSurvey(request)), "Synthetic source write failure");
            return;
        }
        if (mode.EndsWith("-parent-failure", StringComparison.Ordinal))
        {
            VerifyInjectedFailure(() => InvokeManager<TContract, PublishResponse>(
                binding, endpoint, sharedKey, service => service.RePublishSurvey(request)), "An error occurred while updating the entries.");
            return;
        }
        var result = InvokeManager<TContract, PublishResponse>(
            binding, endpoint, sharedKey, service => service.RePublishSurvey(request));
        if (mode == "mixed-related-republish")
        {
            if (result == null || result.PublishInfo == null || result.PublishInfo.IsPulished ||
                result.PublishInfo.StatusText != "Organization Key is invalid.")
                throw new InvalidOperationException("Republishing a mixed-organization hierarchy was not rejected.");
        }
        else if (mode == "related-republish-invalid-child")
        {
            if (result == null || result.PublishInfo == null || result.PublishInfo.IsPulished ||
                result.PublishInfo.StatusText != "One or more survey required fields are missing values.")
                throw new InvalidOperationException("Republishing a hierarchy with an unnamed child was not rejected.");
        }
        else if (mode.EndsWith("-db-failure", StringComparison.Ordinal))
        {
            if (result == null || result.PublishInfo == null || result.PublishInfo.IsPulished ||
                result.PublishInfo.StatusText != "An Error has occurred while publishing your survey.")
                throw new InvalidOperationException("Republishing did not report the injected database failure.");
        }
        else if (mode == "related-republish-invalid-structure")
        {
            if (result == null || result.PublishInfo == null || result.PublishInfo.IsPulished ||
                result.PublishInfo.StatusText != "Survey template contains invalid related views.")
                throw new InvalidOperationException("Republishing a hierarchy with invalid related views was not rejected.");
        }
        else if (result == null || result.PublishInfo == null || !result.PublishInfo.IsPulished ||
                 string.IsNullOrEmpty(result.PublishInfo.URL) ||
                 !result.PublishInfo.URL.EndsWith(surveyId, StringComparison.OrdinalIgnoreCase))
            throw new InvalidOperationException("Republishing the same-organization hierarchy failed.");
        Console.WriteLine("PASS: hosted ManagerService " + version + " " + mode);
    }

    private static void VerifyInjectedFailure(Action publish, string expectedMessage)
    {
        try
        {
            publish();
        }
        catch (FaultException<Epi.Web.Common.Exception.CustomFaultException> ex)
        {
            if (ex.Detail != null && ex.Detail.CustomMessage != null &&
                ex.Detail.CustomMessage.Contains(expectedMessage))
            {
                Console.WriteLine("PASS: hosted ManagerService reports " + expectedMessage);
                return;
            }
            throw;
        }
        throw new InvalidOperationException("The injected failure was not reported: " + expectedMessage);
    }

    private static void VerifyLegacySourceUpdate(string key, string surveyId)
    {
        var client = new AuthenticatedClient("SyntheticDataService", key);
        try
        {
            foreach (bool updateStatus in new[] { false, true })
            {
                var request = new SourceTablesRequest
                {
                    SurveyId = surveyId,
                    List = new List<Epi.Web.Common.DTO.SourceTableDTO>
                    {
                        new Epi.Web.Common.DTO.SourceTableDTO
                        {
                            TableName = "SyntheticPublicationSource",
                            TableXml = "<SourceTable TableName=\"SyntheticPublicationSource\" />",
                            AllowUpdate = true,
                            UpdateStatus = updateStatus
                        }
                    }
                };
                if (client.UpdateSourceTable(request))
                    throw new InvalidOperationException("A legacy source table update reported success without permission support.");
            }
            client.Close();
        }
        finally
        {
            if (client.State != CommunicationState.Closed) client.Abort();
        }
        Console.WriteLine("PASS: direct legacy source updates report unsupported permissions");
    }

    private static string ManagerApplication(string mode)
    {
        return mode.EndsWith("-no-entity-enlist") ? "/no-entity-enlist/"
            : mode.EndsWith("-no-ado-enlist") ? "/no-ado-enlist/" : "/mvc/";
    }

    private static void VerifyEnlistmentFailure(Action publish)
    {
        try
        {
            publish();
        }
        catch (FaultException<Epi.Web.Common.Exception.CustomFaultException> ex)
        {
            if (ex.Detail != null && ex.Detail.CustomMessage != null &&
                ex.Detail.CustomMessage.Contains("Related publishing requires transaction enlistment"))
            {
                Console.WriteLine("PASS: hosted ManagerService rejects disabled transaction enlistment");
                return;
            }
            throw;
        }
        throw new InvalidOperationException("Disabled transaction enlistment was not rejected.");
    }

    private static void VerifyDataServiceSurveyAnswer(
        AuthenticatedClient client,
        string responseId,
        string publisherKey)
    {
        var request = new SurveyAnswerRequest();
        request.ClientTag = "ABC123";
        request.Criteria.SurveyAnswerIdList.Add(responseId);
        request.Criteria.UserPublishKey = Guid.Parse(publisherKey);
        SurveyAnswerResponse response = client.GetSurveyAnswer(request);
        if (response.SurveyResponseList == null ||
            !response.SurveyResponseList.Any(answer =>
                answer.ResponseId == responseId && answer.Status == 0 && answer.XML.Contains("updated")))
            throw new InvalidOperationException("DataService did not return the seeded soft-deleted response through GetSurveyAnswer.");
        if (response.Message != "Please login and provide user credentials before accessing these methods.")
            throw new InvalidOperationException("DataService returned an unexpected login notice: " + response.Message);
        Console.WriteLine("PASS: shared-key client reads the seeded response through DataService GetSurveyAnswer (legacy login notice)");
    }

    private static void VerifyManagerService<TContract>(
        string servicePath,
        int port,
        string sharedKey,
        Func<TContract, OrganizationResponse> invoke)
        where TContract : class
    {
        string address = "https://localhost:" + port + "/mvc/" + servicePath;
        var binding = new BasicHttpBinding(BasicHttpSecurityMode.Transport);
        var endpoint = new EndpointAddress(address);

        ExpectAccessDenied<TContract>(binding, endpoint, null, invoke);
        string wrongKey = (sharedKey[0] == '0' ? "1" : "0") + sharedKey.Substring(1);
        ExpectAccessDenied<TContract>(binding, endpoint, wrongKey, invoke);

        OrganizationResponse response = InvokeManager(binding, endpoint, sharedKey, invoke);
        if (response == null || response.Message != "Invalid Admin Key")
            throw new InvalidOperationException(servicePath + " did not return the expected safe synthetic response.");
        Console.WriteLine("PASS: hosted " + servicePath + " executes GetOrganizationNames with the shared key and rejects missing or incorrect keys");
    }

    private static void ExpectAccessDenied<TContract>(
        BasicHttpBinding binding,
        EndpointAddress endpoint,
        string sharedKey,
        Func<TContract, OrganizationResponse> invoke)
        where TContract : class
    {
        try
        {
            InvokeManager(binding, endpoint, sharedKey, invoke);
            throw new InvalidOperationException(endpoint.Uri.AbsolutePath + " accepted a missing or incorrect shared key.");
        }
        catch (FaultException ex)
        {
            if (!ex.Message.Contains("Access denied."))
                throw new InvalidOperationException(endpoint.Uri.AbsolutePath + " returned an unexpected authorization fault.", ex);
        }
    }

    private static TResponse InvokeManager<TContract, TResponse>(
        BasicHttpBinding binding,
        EndpointAddress endpoint,
        string sharedKey,
        Func<TContract, TResponse> invoke)
        where TContract : class
    {
        var factory = new ChannelFactory<TContract>(binding, endpoint);
        if (sharedKey != null)
            factory.Endpoint.EndpointBehaviors.Add(new DataServiceClientAuthorizationBehavior(sharedKey));

        TContract channel = null;
        try
        {
            channel = factory.CreateChannel();
            return invoke(channel);
        }
        finally
        {
            var communicationObject = channel as ICommunicationObject;
            if (communicationObject != null && communicationObject.State != CommunicationState.Closed)
                communicationObject.Abort();
            if (factory.State != CommunicationState.Closed)
                factory.Abort();
        }
    }

    private static void VerifyOrganizationInfo(int port, string sharedKey, string adminKey)
    {
        var binding = new BasicHttpBinding(BasicHttpSecurityMode.Transport);
        var endpoint = new EndpointAddress("https://localhost:" + port + "/mvc/SurveyManagerService.svc");
        var request = new OrganizationRequest { AdminSecurityKey = Guid.Parse(adminKey) };
        OrganizationResponse response = InvokeManager<IManagerService, OrganizationResponse>(
            binding, endpoint, sharedKey, service => service.GetOrganizationInfo(request));
        if (response.OrganizationList == null || !response.OrganizationList.Any(org => org.Organization == "Synthetic organization"))
            throw new InvalidOperationException("ManagerService V1 did not return the seeded organization through GetOrganizationInfo.");
        Console.WriteLine("PASS: hosted ManagerService V1 GetOrganizationInfo returns the synthetic organization");
    }

    private static void VerifySurveyInfo<TContract>(
        string servicePath,
        int port,
        string sharedKey,
        string surveyId,
        string organizationKey,
        string publisherKey)
        where TContract : class, IManagerService
    {
        var binding = new BasicHttpBinding(BasicHttpSecurityMode.Transport);
        var endpoint = new EndpointAddress("https://localhost:" + port + "/mvc/" + servicePath);
        var request = new SurveyInfoRequest();
        request.Criteria.OrganizationKey = Guid.Parse(organizationKey);
        request.Criteria.UserPublishKey = Guid.Parse(publisherKey);
        request.Criteria.SurveyIdList.Add(surveyId);
        SurveyInfoResponse response = InvokeManager<TContract, SurveyInfoResponse>(
            binding, endpoint, sharedKey, service => service.GetSurveyInfo(request));
        if (response.SurveyInfoList == null ||
            !response.SurveyInfoList.Any(survey => survey.SurveyId == surveyId && survey.SurveyName == "Synthetic survey"))
            throw new InvalidOperationException(servicePath + " did not return the seeded survey through GetSurveyInfo.");
        Console.WriteLine("PASS: hosted " + servicePath + " GetSurveyInfo returns the synthetic survey");
    }

    private static void VerifySurveyAnswer<TContract>(
        string servicePath,
        int port,
        string sharedKey,
        string surveyId,
        string responseId,
        string organizationKey,
        string publisherKey)
        where TContract : class, IManagerService
    {
        var binding = new BasicHttpBinding(BasicHttpSecurityMode.Transport);
        var endpoint = new EndpointAddress("https://localhost:" + port + "/mvc/" + servicePath);
        var request = new SurveyAnswerRequest();
        request.Criteria.SurveyId = surveyId;
        request.Criteria.StatusId = -1;
        request.Criteria.PageNumber = -1;
        request.Criteria.PageSize = -1;
        request.Criteria.OrganizationKey = Guid.Parse(organizationKey);
        request.Criteria.UserPublishKey = Guid.Parse(publisherKey);
        SurveyAnswerResponse response = InvokeManager<TContract, SurveyAnswerResponse>(
            binding, endpoint, sharedKey, service => service.GetSurveyAnswer(request));
        if (response.SurveyResponseList == null ||
            !response.SurveyResponseList.Any(answer =>
                answer.ResponseId == responseId && answer.SurveyId == surveyId &&
                answer.Status == 0 && answer.XML.Contains("updated")))
        {
            string rows = response.SurveyResponseList == null
                ? "null"
                : string.Join("; ", response.SurveyResponseList.Select(answer =>
                    answer.ResponseId + "|" + answer.SurveyId + "|status=" + answer.Status +
                    "|xml=" + (answer.XML ?? "<null>")));
            throw new InvalidOperationException(servicePath + " returned message '" + response.Message +
                "' and response rows [" + rows + "] instead of the seeded response through GetSurveyAnswer.");
        }
        Console.WriteLine("PASS: hosted " + servicePath + " GetSurveyAnswer returns the soft-deleted synthetic response");
    }

    private static void VerifySurveyControls<TContract>(string servicePath, int port, string sharedKey, string surveyId)
        where TContract : class, IManagerServiceV2
    {
        var binding = new BasicHttpBinding(BasicHttpSecurityMode.Transport);
        var endpoint = new EndpointAddress("https://localhost:" + port + "/mvc/" + servicePath);
        var response = InvokeManager<TContract, SurveyControlsResponse>(
            binding,
            endpoint,
            sharedKey,
            service => service.GetSurveyControlList(new SurveyControlsRequest { SurveyId = surveyId }));
        if (response.SurveyControlList == null ||
            !response.SurveyControlList.Any(control => control.ControlId == "Question1" && control.ControlPrompt == "Synthetic question"))
            throw new InvalidOperationException(servicePath + " did not return the seeded Question1 control.");
        Console.WriteLine("PASS: hosted " + servicePath + " GetSurveyControlList returns the seeded question");
    }

    private static void VerifyV4OrganizationOperations(int port, string sharedKey, string surveyId, string organizationKey)
    {
        var binding = new BasicHttpBinding(BasicHttpSecurityMode.Transport);
        var endpoint = new EndpointAddress("https://localhost:" + port + "/mvc/SurveyManagerServiceV4.svc");
        var validRequest = new OrganizationRequest();
        validRequest.Organization.OrganizationKey = organizationKey;
        bool isValid = InvokeManager<IManagerServiceV4, bool>(
            binding, endpoint, sharedKey, service => service.ValidateOrganization(validRequest));
        if (!isValid)
            throw new InvalidOperationException("ManagerService V4 rejected the seeded organization key.");

        var invalidRequest = new OrganizationRequest();
        invalidRequest.Organization.OrganizationKey = Guid.NewGuid().ToString();
        bool isInvalid = InvokeManager<IManagerServiceV4, bool>(
            binding, endpoint, sharedKey, service => service.ValidateOrganization(invalidRequest));
        if (isInvalid)
            throw new InvalidOperationException("ManagerService V4 accepted an unknown organization key.");
        Console.WriteLine("PASS: hosted ManagerService V4 validates the seeded organization and rejects an unknown key");

        SurveyInfoResponse surveys = InvokeManager<IManagerServiceV4, SurveyInfoResponse>(
            binding, endpoint, sharedKey, service => service.GetAllSurveysByOrgKey(organizationKey));
        if (surveys.SurveyInfoList == null || !surveys.SurveyInfoList.Any(survey => survey.SurveyId == surveyId))
            throw new InvalidOperationException("ManagerService V4 did not list the seeded survey for its organization.");
        Console.WriteLine("PASS: hosted ManagerService V4 GetAllSurveysByOrgKey returns the seeded survey");
    }
#endif
}
