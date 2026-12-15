using System;
using System.IO;
using System.Net;
using System.Text;
using Newtonsoft.Json.Linq;

namespace Epi.Web.IntegrationTests.Hosting
{
    internal sealed class ApiResult
    {
        public int Status { get; set; }
        public string Location { get; set; }
        public string Body { get; set; }

        public JObject Json { get { return JObject.Parse(Body); } }

        public override string ToString()
        {
            string body = Body ?? "";
            return "HTTP " + Status + ": " + (body.Length > 400 ? body.Substring(0, 400) : body);
        }
    }

    /// <summary>Calls the SurveyResponseApi Web API hosted by the plain-HTTP IIS Express site.</summary>
    internal static class ResponseApi
    {
        public const string DisabledApplication = "mvc";
        public const string EnabledApplication = "integrated";

        public static string Body(string idName, Guid id, string answer)
        {
            return "{\"" + idName + "\":\"" + id + "\",\"Question1\":\"" + answer + "\"}";
        }

        public static ApiResult Send(HostedEnvironment environment, string application, string method, string surveyHeader, string body)
        {
            var request = (HttpWebRequest)WebRequest.Create(
                "http://localhost:" + environment.HttpPort + "/" + application + "/api/SurveyResponseApi");
            request.Proxy = null;
            request.Timeout = 30000;
            request.AllowAutoRedirect = false;
            request.Method = method;
            request.Accept = "application/json";
            if (surveyHeader != null) request.Headers.Add("SurveyId", surveyHeader);
            byte[] bytes = Encoding.UTF8.GetBytes(body);
            request.ContentType = "application/json; charset=utf-8";
            request.ContentLength = bytes.Length;
            using (Stream stream = request.GetRequestStream())
                stream.Write(bytes, 0, bytes.Length);

            HttpWebResponse response;
            try
            {
                response = (HttpWebResponse)request.GetResponse();
            }
            catch (WebException ex)
            {
                if (ex.Response == null) throw;
                response = (HttpWebResponse)ex.Response;
            }
            using (response)
            using (var reader = new StreamReader(response.GetResponseStream()))
            {
                return new ApiResult
                {
                    Status = (int)response.StatusCode,
                    Location = response.Headers["Location"],
                    Body = reader.ReadToEnd()
                };
            }
        }
    }
}
