using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using NUnit.Framework;

namespace Epi.Web.IntegrationTests.Database
{
    /// <summary>A direct connection to the hosted synthetic database used for seeding, assertions and fault injection.</summary>
    internal sealed class PublishingDatabase : IDisposable
    {
        private readonly SqlConnection connection;

        public PublishingDatabase(string connectionString)
        {
            connection = new SqlConnection(connectionString);
            connection.Open();
        }

        public SqlConnection Connection { get { return connection; } }

        /// <summary>The source-table object read by <see cref="Snapshot"/>; fault injection may temporarily rename the real table.</summary>
        public string SourceTable { get; set; } = "dbo.SourceTables";

        public int Execute(string sql, params (string name, object value)[] parameters)
        {
            using (SqlCommand command = Create(sql, parameters))
                return command.ExecuteNonQuery();
        }

        public T Scalar<T>(string sql, params (string name, object value)[] parameters)
        {
            using (SqlCommand command = Create(sql, parameters))
            {
                object value = command.ExecuteScalar();
                return value == null || value == DBNull.Value ? default(T) : (T)Convert.ChangeType(value, typeof(T));
            }
        }

        public List<object[]> Rows(string sql, params (string name, object value)[] parameters)
        {
            var rows = new List<object[]>();
            using (SqlCommand command = Create(sql, parameters))
            using (SqlDataReader reader = command.ExecuteReader())
            {
                while (reader.Read())
                {
                    var row = new object[reader.FieldCount];
                    reader.GetValues(row);
                    rows.Add(row);
                }
            }
            return rows;
        }

        public SqlCommand Create(string sql, params (string name, object value)[] parameters)
        {
            SqlCommand command = connection.CreateCommand();
            command.CommandText = sql;
            foreach (var parameter in parameters)
                command.Parameters.AddWithValue(parameter.name, parameter.value ?? DBNull.Value);
            return command;
        }

        public int SurveyCount()
        {
            return Scalar<int>("SELECT COUNT(*) FROM dbo.SurveyMetaData;");
        }

        public int ResponseCount()
        {
            return Scalar<int>("SELECT COUNT(*) FROM dbo.SurveyResponse;");
        }

        /// <summary>Serializes the survey, response, source-table and datasource tables for exact before/after comparison.</summary>
        public PublicationSnapshot Snapshot()
        {
            string sql = @"
SELECT CONVERT(nvarchar(max), (SELECT * FROM dbo.SurveyMetaData ORDER BY SurveyId FOR XML RAW, ELEMENTS XSINIL, TYPE)),
       CONVERT(nvarchar(max), (SELECT * FROM dbo.SurveyResponse ORDER BY ResponseId FOR XML RAW, ELEMENTS XSINIL, TYPE)),
       CONVERT(nvarchar(max), (SELECT * FROM " + SourceTable + @" ORDER BY FormId, SourceTableName FOR XML RAW, ELEMENTS XSINIL, TYPE)),
       COALESCE(CONVERT(nvarchar(max), (SELECT * FROM dbo.EIDatasource ORDER BY DatasourceID FOR XML RAW, ELEMENTS XSINIL, TYPE)), N'');";
            using (SqlCommand command = Create(sql))
            using (SqlDataReader reader = command.ExecuteReader())
            {
                if (!reader.Read() || reader.IsDBNull(0) || reader.IsDBNull(1) || reader.IsDBNull(2))
                    throw new InvalidOperationException("Could not snapshot the synthetic publishing tables.");
                return new PublicationSnapshot(reader.GetString(0), reader.GetString(1), reader.GetString(2), reader.GetString(3));
            }
        }

        public void Dispose()
        {
            connection.Dispose();
        }
    }

    internal sealed class PublicationSnapshot
    {
        private readonly string surveys;
        private readonly string responses;
        private readonly string sources;
        private readonly string datasources;

        public PublicationSnapshot(string surveys, string responses, string sources, string datasources)
        {
            this.surveys = surveys;
            this.responses = responses;
            this.sources = sources;
            this.datasources = datasources;
        }

        public string Responses { get { return responses; } }

        public void AssertUnchangedFrom(PublicationSnapshot before, string because)
        {
            Assert.That(surveys, Is.EqualTo(before.surveys), because + ": SurveyMetaData changed.");
            Assert.That(responses, Is.EqualTo(before.responses), because + ": SurveyResponse changed.");
            Assert.That(sources, Is.EqualTo(before.sources), because + ": SourceTables changed.");
            Assert.That(datasources, Is.EqualTo(before.datasources), because + ": EIDatasource changed.");
        }
    }
}
