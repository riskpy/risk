/*
--------------------------------- MIT License ---------------------------------
Copyright (c) 2019 - 2026 jtsoya539, DamyGenius and RISK contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
-------------------------------------------------------------------------------
*/

using System.Collections.Generic;
using System.Linq;
using System.Net.Mime;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.OpenApi;
using Risk.API.Common.Attributes;
using Risk.Common.Helpers;
using Swashbuckle.AspNetCore.SwaggerGen;

namespace Risk.API.Common.Filters
{
    public class SecurityRequirementsOperationFilter : IOperationFilter
    {
        public void Apply(OpenApiOperation operation, OperationFilterContext context)
        {
            var securityRequirement = new OpenApiSecurityRequirement();

            var content = new Dictionary<string, IOpenApiMediaType>
            {
                [MediaTypeNames.Text.Plain] = new OpenApiMediaType
                {
                    Schema = new OpenApiSchema()
                    {
                        Type = JsonSchemaType.String
                    }
                }
            };

            var allowAnyClientAttributes = context.MethodInfo.GetCustomAttributes(true).OfType<AllowAnyClientAttribute>();

            if (!allowAnyClientAttributes.Any())
            {
                // Add OpenApi Security Scheme
                securityRequirement.Add(new OpenApiSecuritySchemeReference(RiskConstants.SECURITY_SCHEME_RISK_APP_KEY, context.Document), new List<string>());

                // Add Http Response
                if (!operation.Responses.ContainsKey(StatusCodes.Status403Forbidden.ToString()))
                {
                    operation.Responses.Add(StatusCodes.Status403Forbidden.ToString(), new OpenApiResponse
                    {
                        Description = RiskConstants.SWAGGER_RESPONSE_403,
                        Content = content
                    });
                }
            }

            var authorizeAttributes = context.MethodInfo.DeclaringType.GetCustomAttributes(true).Union(context.MethodInfo.GetCustomAttributes(true)).OfType<AuthorizeAttribute>();
            var allowAnonymousAttributes = context.MethodInfo.GetCustomAttributes(true).OfType<AllowAnonymousAttribute>();

            if (authorizeAttributes.Any() && !allowAnonymousAttributes.Any())
            {
                // Add OpenApi Security Scheme
                securityRequirement.Add(new OpenApiSecuritySchemeReference(RiskConstants.SECURITY_SCHEME_ACCESS_TOKEN, context.Document), new List<string>());

                // Add Http Response
                if (!operation.Responses.ContainsKey(StatusCodes.Status401Unauthorized.ToString()))
                {
                    operation.Responses.Add(StatusCodes.Status401Unauthorized.ToString(), new OpenApiResponse
                    {
                        Description = RiskConstants.SWAGGER_RESPONSE_401,
                        Content = content
                    });
                }
            }

            // Add OpenApi Security Requirement
            if (operation.Security == null)
            {
                operation.Security = new List<OpenApiSecurityRequirement>();
            }
            operation.Security.Add(securityRequirement);
        }
    }
}