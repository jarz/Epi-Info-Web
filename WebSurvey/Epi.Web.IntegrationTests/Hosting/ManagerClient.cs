using System;
using System.ServiceModel;
using Epi.Web.Common.Message;
using Epi.Web.Common.Security;
using Epi.Web.WCF.SurveyService;

namespace Epi.Web.IntegrationTests.Hosting
{
    internal static class ManagerEndpoints
    {
        public const string V1 = "SurveyManagerService.svc";
        public const string V2 = "SurveyManagerServicev2.svc";
        public const string V3 = "SurveyManagerServiceV3.svc";
        public const string V4 = "SurveyManagerServiceV4.svc";

        public static string ForVersion(int version)
        {
            switch (version)
            {
                case 1: return V1;
                case 2: return V2;
                case 3: return V3;
                case 4: return V4;
                default: throw new ArgumentOutOfRangeException("version", "Expected ManagerService version 1, 2, 3 or 4.");
            }
        }
    }

    /// <summary>Opens a short-lived channel with the shared-key authorization behavior and always aborts it.</summary>
    internal static class Wcf
    {
        public const string Mvc = "mvc";
        public const string NoEntityEnlist = "no-entity-enlist";
        public const string NoAdoEnlist = "no-ado-enlist";

        public static TResult Invoke<TContract, TResult>(Uri address, string sharedKey, Func<TContract, TResult> call)
            where TContract : class
        {
            var binding = new BasicHttpBinding(BasicHttpSecurityMode.Transport);
            var factory = new ChannelFactory<TContract>(binding, new EndpointAddress(address));
            if (sharedKey != null)
                factory.Endpoint.EndpointBehaviors.Add(new DataServiceClientAuthorizationBehavior(sharedKey));

            TContract channel = null;
            try
            {
                channel = factory.CreateChannel();
                return call(channel);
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
    }

    /// <summary>A ManagerService version addressed through the operations shared by V1-V4.</summary>
    internal sealed class ManagerClient
    {
        private readonly HostedEnvironment environment;
        private readonly int version;
        private readonly string application;
        private readonly string sharedKey;

        public ManagerClient(HostedEnvironment environment, int version, string application = Wcf.Mvc, string sharedKey = null)
            : this(environment, version, application, sharedKey ?? environment.SharedKey, 0)
        {
        }

        // The extra parameter only distinguishes this overload, which accepts a null key.
        private ManagerClient(HostedEnvironment environment, int version, string application, string sharedKey, int unused)
        {
            this.environment = environment;
            this.version = version;
            this.application = application;
            this.sharedKey = sharedKey;
        }

        /// <summary>The same endpoint addressed without the shared-key header.</summary>
        public ManagerClient WithoutSharedKey()
        {
            return new ManagerClient(environment, version, application, null, 0);
        }

        public string Label { get { return "V" + version; } }

        public PublishResponse Publish(PublishRequest request)
        {
            return Invoke(service => service.PublishSurvey(request));
        }

        public PublishResponse RePublish(PublishRequest request)
        {
            return Invoke(service => service.RePublishSurvey(request));
        }

        public TResult Invoke<TResult>(Func<IManagerService, TResult> call)
        {
            Uri address = environment.Address(application, ManagerEndpoints.ForVersion(version));
            switch (version)
            {
                case 1: return Wcf.Invoke<IManagerService, TResult>(address, sharedKey, call);
                case 2: return Wcf.Invoke<IManagerServiceV2, TResult>(address, sharedKey, call);
                case 3: return Wcf.Invoke<IManagerServiceV3, TResult>(address, sharedKey, call);
                default: return Wcf.Invoke<IManagerServiceV4, TResult>(address, sharedKey, call);
            }
        }
    }
}
