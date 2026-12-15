using System;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests.Hosting
{
    /// <summary>
    /// Connection details for the hosted Web Survey stack. The PowerShell harness provisions the stack and
    /// passes these values through process environment variables; they are never logged.
    /// </summary>
    internal sealed class HostedEnvironment
    {
        private static readonly object Gate = new object();
        private static HostedEnvironment current;

        public int Port { get; private set; }
        public int HttpPort { get; private set; }
        public string Thumbprint { get; private set; }
        public string SqlConnectionString { get; private set; }
        public string SharedKey { get; private set; }
        public string OrganizationKey { get; private set; }
        public string PublisherKey { get; private set; }
        public string AdminKey { get; private set; }
        public string ForeignOrganizationKey { get; private set; }
        public string SeedSurveyId { get; private set; }
        public string SeedResponseId { get; private set; }

        public Uri Address(string application, string servicePath)
        {
            return new Uri("https://localhost:" + Port + "/" + application.Trim('/') + "/" + servicePath);
        }

        public Uri RootAddress(string servicePath)
        {
            return new Uri("https://localhost:" + Port + "/" + servicePath);
        }

        public string WrongSharedKey()
        {
            return (SharedKey[0] == '0' ? "1" : "0") + SharedKey.Substring(1);
        }

        /// <summary>Returns null when the harness did not configure the hosted stack.</summary>
        public static HostedEnvironment TryLoad()
        {
            lock (Gate)
            {
                if (current != null) return current;
                string port = Read("EPI_HOSTED_PORT");
                string sql = Read("EPI_HOSTED_SQL_CONNECTION");
                string sharedKey = Read("EPI_SYNTHETIC_WCF_KEY");
                int parsedPort;
                if (!int.TryParse(port, out parsedPort) || string.IsNullOrEmpty(sql) || string.IsNullOrEmpty(sharedKey))
                    return null;
                int httpPort;
                if (!int.TryParse(Required("EPI_HOSTED_HTTP_PORT"), out httpPort))
                    throw new InvalidOperationException("The hosted test environment variable EPI_HOSTED_HTTP_PORT is not a port number.");
                current = new HostedEnvironment
                {
                    Port = parsedPort,
                    HttpPort = httpPort,
                    Thumbprint = Required("EPI_HOSTED_THUMBPRINT"),
                    SqlConnectionString = sql,
                    SharedKey = sharedKey,
                    OrganizationKey = Required("EPI_HOSTED_ORGANIZATION_KEY"),
                    PublisherKey = Required("EPI_HOSTED_PUBLISHER_KEY"),
                    AdminKey = Required("EPI_HOSTED_ADMIN_KEY"),
                    ForeignOrganizationKey = Required("EPI_HOSTED_FOREIGN_ORGANIZATION_KEY"),
                    SeedSurveyId = Required("EPI_HOSTED_SURVEY_ID"),
                    SeedResponseId = Required("EPI_HOSTED_RESPONSE_ID")
                };
                return current;
            }
        }

        public static HostedEnvironment Require()
        {
            HostedEnvironment environment = TryLoad();
            if (environment == null)
                Assert.Inconclusive("The hosted Web Survey stack is not configured; run these tests through eng\\Invoke-WebHostedWcfProbe.ps1.");
            return environment;
        }

        private static string Read(string name)
        {
            return Environment.GetEnvironmentVariable(name, EnvironmentVariableTarget.Process);
        }

        private static string Required(string name)
        {
            string value = Read(name);
            if (string.IsNullOrEmpty(value))
                throw new InvalidOperationException("The hosted test environment variable " + name + " is missing.");
            return value;
        }
    }
}
