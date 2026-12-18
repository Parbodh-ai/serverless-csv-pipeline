# the user directory: stores users + password rules
resource "aws_cognito_user_pool" "users" {
  name = "csv-users"

  password_policy {
    minimum_length    = 8
    require_lowercase = true
    require_uppercase = true
    require_numbers   = true
    require_symbols   = false
  }
}

# the "app" that is allowed to log users in (no secret, like a web/mobile app)
resource "aws_cognito_user_pool_client" "app" {
  name                = "csv-app"
  user_pool_id        = aws_cognito_user_pool.users.id
  generate_secret     = false
  explicit_auth_flows = ["ALLOW_USER_PASSWORD_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
}

# a test user with a random password (no human-typed passwords in code)
resource "random_password" "test_user" {
  length           = 16
  special          = false
  min_upper        = 1
  min_lower        = 1
  min_numeric      = 1
}

resource "aws_cognito_user" "test" {
  user_pool_id = aws_cognito_user_pool.users.id
  username     = "simran"
  password     = random_password.test_user.result # sets a permanent password
}