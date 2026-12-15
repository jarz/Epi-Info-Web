using System;
using Epi.Web.IntegrationTests.Database;
using Epi.Web.IntegrationTests.Hosting;
using Epi.Web.WCF.SurveyService;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests
{
    /// <summary>Base class for tests that need the hosted stack and a direct database connection.</summary>
    public abstract class HostedTestBase
    {
        internal HostedEnvironment Hosted { get; private set; }
        internal PublishingDatabase Db { get; private set; }

        [SetUp]
        public void ConnectToHostedStack()
        {
            Hosted = HostedEnvironment.Require();
            Db = new PublishingDatabase(Hosted.SqlConnectionString);
        }

        [TearDown]
        public void DisconnectFromHostedStack()
        {
            if (Db != null) Db.Dispose();
            Db = null;
        }

        internal ManagerClient Manager(int version, string application = Wcf.Mvc, string sharedKey = null)
        {
            return new ManagerClient(Hosted, version, application, sharedKey);
        }

        internal TResult ManagerV4<TResult>(Func<IManagerServiceV4, TResult> call)
        {
            return Wcf.Invoke(Hosted.Address(Wcf.Mvc, ManagerEndpoints.V4), Hosted.SharedKey, call);
        }
    }
}
