using System.Configuration;
using System;
using Epi.Web.Common.Security;
using System.Data.Entity.Core.EntityClient;
using System.Data.SqlClient;

namespace Epi.Web.EF
{
    /// <summary>
    /// DataObjectFactory caches the connectionstring so that the context can be created quickly.
    /// </summary>
    public static class DataObjectFactory
    {
        private static readonly string _connectionString;
        public static readonly string _ADOConnectionString;
        /// <summary>
        /// Static constructor. Reads the connectionstring from web.config just once.
        /// </summary>
        static DataObjectFactory()
        {
            try
            {
                //  string connectionStringName = ConfigurationManager.AppSettings.Get("ConnectionStringName");
                string connectionStringName = "EIWSEntities";
                string AdoConnectionStringName = "EIWSADO";
                //Decrypt connection string here
                _connectionString = Cryptography.Decrypt(ConfigurationManager.ConnectionStrings[connectionStringName].ConnectionString);
                _connectionString = _connectionString.Replace("&quot;", "'");
               // _connectionString =  ConfigurationManager.ConnectionStrings[connectionStringName].ConnectionString;

                _ADOConnectionString = Cryptography.Decrypt(ConfigurationManager.ConnectionStrings[AdoConnectionStringName].ConnectionString);
            
            }
            catch (Exception ex) 
                {
                    throw (ex);
                }
        }

        /// <summary>
        /// Creates the Context using the current connectionstring.
        /// </summary>
        /// <remarks>
        /// Gof pattern: Factory method. 
        /// </remarks>
        /// <returns>Action Entities context.</returns>
        public static Epi.Web.EF.EIWSEntities CreateContext()
        {


            var ConnectionObj = new Epi.Web.EF.EIWSEntities(_connectionString); 


           
            return ConnectionObj;
        }
        internal static void ValidatePublicationTransactionEnlistment()
        {
            var entity = new EntityConnectionStringBuilder(_connectionString);
            var entitySql = new SqlConnectionStringBuilder(entity.ProviderConnectionString);
            var adoSql = new SqlConnectionStringBuilder(_ADOConnectionString);
            if (!entitySql.Enlist || !adoSql.Enlist)
            {
                throw new InvalidOperationException("Related publishing requires transaction enlistment in both EIWSEntities and EIWSADO connection strings.");
            }
        }
        //public static Epi.Web.EF.SurveyMetaData CreateSurveyMetaData()
        //{
        //    return new Epi.Web.EF.SurveyMetaData();
        //}

        //public static Epi.Web.EF.SurveyResponse CreateSurveyResponse()
        //{
        //    return new Epi.Web.EF.SurveyResponse();
        //}
        //public static Epi.Web.EF.Organization CreateOrganization()
        //{
        //    return new Epi.Web.EF.Organization();
        //}
    }
}
