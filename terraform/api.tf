resource "aws_apigatewayv2_api" "api" {
  name          = "csv-api"
  protocol_type = "HTTP"
}

# connects API Gateway to the csv-api lambda
resource "aws_apigatewayv2_integration" "lambda" {
  api_id                 = aws_apigatewayv2_api.api.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.api.invoke_arn
  payload_format_version = "2.0"
}

# the ticket checker at the front door
resource "aws_apigatewayv2_authorizer" "cognito" {
  api_id           = aws_apigatewayv2_api.api.id
  name             = "cognito-jwt"
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]

  jwt_configuration {
    audience = [aws_cognito_user_pool_client.app.id]                            # ticket must be for OUR app
    issuer   = "${local.cognito_issuer_base}/${aws_cognito_user_pool.users.id}" # ticket must come from OUR user pool
  }
}

# routes that need a login
resource "aws_apigatewayv2_route" "protected" {
  for_each           = toset(["POST /upload", "GET /reports/{file}"])
  api_id             = aws_apigatewayv2_api.api.id
  route_key          = each.value
  target             = "integrations/${aws_apigatewayv2_integration.lambda.id}"
  authorization_type = var.enable_api_auth ? "JWT" : "NONE"
  authorizer_id      = var.enable_api_auth ? aws_apigatewayv2_authorizer.cognito.id : null
}

# admin route: no login, protected by the admin token instead (checked in code)
resource "aws_apigatewayv2_route" "admin_delete" {
  api_id    = aws_apigatewayv2_api.api.id
  route_key = "DELETE /reports/{file}"
  target    = "integrations/${aws_apigatewayv2_integration.lambda.id}"
}

# auto-deploys every change
resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.api.id
  name        = "$default"
  auto_deploy = true
}

resource "aws_lambda_permission" "apigw" {
  statement_id  = "apigw-invoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.api.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.api.execution_arn}/*"
}