using System.ServiceModel;
using Epi.Web.Common.Message;
using Epi.Web.IntegrationTests.Hosting;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests
{
    /// <summary>Every ManagerService version requires the shared key before any operation runs.</summary>
    [TestFixture]
    public sealed class ManagerServiceAuthenticationTests : HostedTestBase
    {
        [Test]
        public void GetOrganizationNames_WithoutSharedKey_IsDenied([Values(1, 2, 3, 4)] int version)
        {
            ManagerClient client = Manager(version).WithoutSharedKey();

            Assert.That(() => client.Invoke(service => service.GetOrganizationNames(new OrganizationRequest())),
                Throws.InstanceOf<FaultException>().And.Message.Contains("Access denied."));
        }

        [Test]
        public void GetOrganizationNames_WithWrongSharedKey_IsDenied([Values(1, 2, 3, 4)] int version)
        {
            ManagerClient client = Manager(version, sharedKey: Hosted.WrongSharedKey());

            Assert.That(() => client.Invoke(service => service.GetOrganizationNames(new OrganizationRequest())),
                Throws.InstanceOf<FaultException>().And.Message.Contains("Access denied."));
        }

        [Test]
        public void GetOrganizationNames_WithSharedKey_ReachesTheService([Values(1, 2, 3, 4)] int version)
        {
            OrganizationResponse response = Manager(version).Invoke(service => service.GetOrganizationNames(new OrganizationRequest()));

            Assert.That(response, Is.Not.Null);
            Assert.That(response.Message, Is.EqualTo("Invalid Admin Key"));
        }
    }
}
