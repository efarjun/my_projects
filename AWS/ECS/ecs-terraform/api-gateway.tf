# VPC Link
resource "aws_api_gateway_vpc_link" "abc_vpc_link" {
  name        = "vpcl-abc-${terraform.workspace}-01"
  description = "VPC Link for abc API Gateway"
  target_arns = [data.aws_lb.nlb_lb.arn]
}

# Rest API Gateway
resource "aws_api_gateway_rest_api" "abc_rest_api_gateway" {
  body = jsonencode({
    openapi = "3.0.1"
    info = {
      title   = "api-abc-${terraform.workspace}-01"
      version = "1.0"
    }
  })

  name = "api-abc-${terraform.workspace}-01"

  endpoint_configuration {
    types = ["REGIONAL"]
  }
}

#API Stage
resource "aws_api_gateway_stage" "abc_rest_api_gateway_stage" {
  deployment_id        = aws_api_gateway_deployment.abc_rest_api_gateway_deployment.id
  rest_api_id          = aws_api_gateway_rest_api.abc_rest_api_gateway.id
  stage_name           = terraform.workspace
  xray_tracing_enabled = true

  access_log_settings {
    destination_arn = "arn:aws:logs:us-east-1:${data.aws_caller_identity.current.account_id}:log-group:/aws/apigateway/api-abc-${terraform.workspace}-01"
    format = jsonencode({
      caller          = "$context.identity.caller"
      httpMethod      = "$context.httpMethod"
      ip              = "$context.identity.sourceIp"
      protocol        = "$context.protocol"
      requestId       = "$context.requestId"
      requestTime     = "$context.requestTime"
      resourcePath    = "$context.resourcePath"
      responseLatency = "$context.responseLatency"
      responseLength  = "$context.responseLength"
      status          = "$context.status"
      user            = "$context.identity.user"
    })
  }
}

# Resource
### /example1
resource "aws_api_gateway_resource" "example1_resource" {
  rest_api_id = aws_api_gateway_rest_api.abc_rest_api_gateway.id
  parent_id   = aws_api_gateway_rest_api.abc_rest_api_gateway.root_resource_id
  path_part   = "example1"
}

### /example1/eligibility
resource "aws_api_gateway_resource" "example1_eligibility_resource" {
  rest_api_id = aws_api_gateway_rest_api.abc_rest_api_gateway.id
  parent_id   = aws_api_gateway_resource.example1_resource.id
  path_part   = "eligibility"
}

# Method
## example1/eligibility/inquiry/services/getBenefitEligibility
resource "aws_api_gateway_method" "example1_eligibility_inquiry_services_getBenefitEligibility_method" {
  rest_api_id   = aws_api_gateway_rest_api.abc_rest_api_gateway.id
  resource_id   = aws_api_gateway_resource.example1_eligibility_inquiry_services_getBenefitEligibility_resource.id
  http_method   = "POST"
  authorization = "CUSTOM"
  authorizer_id = data.terraform_remote_state.example1-authorizer.outputs.example1-api-gateway-authorizer
}

resource "aws_api_gateway_method" "example1_oauth2_token_method" {
  rest_api_id   = aws_api_gateway_rest_api.abc_rest_api_gateway.id
  resource_id   = aws_api_gateway_resource.example1_oauth2_token_resource.id
  http_method   = "POST"
  authorization = "NONE"
}

# Integration
## /example1/eligibility/inquiry/services/getBenefitEligibility
resource "aws_api_gateway_integration" "example1_eligibility_inquiry_services_getBenefitEligibility_integration" {
  rest_api_id             = aws_api_gateway_rest_api.abc_rest_api_gateway.id
  resource_id             = aws_api_gateway_resource.example1_eligibility_inquiry_services_getBenefitEligibility_resource.id
  http_method             = aws_api_gateway_method.example1_eligibility_inquiry_services_getBenefitEligibility_method.http_method
  integration_http_method = "POST"
  type                    = "HTTP_PROXY"
  uri                     = "http://${data.aws_lb.nlb_lb.dns_name}:9911/example1/eligibility/inquiry/services/getBenefitEligibility"
  connection_type         = "VPC_LINK"
  connection_id           = aws_api_gateway_vpc_link.abc_vpc_link.id
}

resource "aws_api_gateway_integration" "example1_oauth2_token_integration" {
  rest_api_id             = aws_api_gateway_rest_api.abc_rest_api_gateway.id
  resource_id             = aws_api_gateway_resource.example1_oauth2_token_resource.id
  http_method             = aws_api_gateway_method.example1_oauth2_token_method.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = data.aws_lambda_function.example1_authorizer_function.invoke_arn
}
