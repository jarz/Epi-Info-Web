using System;
using System.Net;
using System.Net.Security;
using System.Security.Cryptography.X509Certificates;
using NUnit.Framework;
using Epi.Web.IntegrationTests.Hosting;

// A SetUpFixture applies to every fixture in its namespace and below, so it lives in the root namespace.
namespace Epi.Web.IntegrationTests
{
    /// <summary>Pins the hosted stack's certificate for the fixture's localhost port, then restores the process default.</summary>
    [SetUpFixture]
    public sealed class HostedCertificatePin
    {
        private RemoteCertificateValidationCallback previous;
        private bool pinned;

        [OneTimeSetUp]
        public void Pin()
        {
            HostedEnvironment environment = HostedEnvironment.TryLoad();
            if (environment == null) return;

            previous = ServicePointManager.ServerCertificateValidationCallback;
            int port = environment.Port;
            string thumbprint = environment.Thumbprint;
            ServicePointManager.ServerCertificateValidationCallback =
                delegate (object sender, X509Certificate certificate, X509Chain chain, SslPolicyErrors errors)
                {
                    var request = sender as HttpWebRequest;
                    return request != null && request.RequestUri.Host == "localhost" &&
                        request.RequestUri.Port == port && certificate != null &&
                        string.Equals(certificate.GetCertHashString(), thumbprint, StringComparison.OrdinalIgnoreCase);
                };
            pinned = true;
        }

        [OneTimeTearDown]
        public void Restore()
        {
            if (pinned) ServicePointManager.ServerCertificateValidationCallback = previous;
        }
    }
}
