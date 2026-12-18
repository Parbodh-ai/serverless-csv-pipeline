# terraform generates a strong random token, no human ever types it
resource "random_password" "admin_token" {
  length  = 32
  special = false
}

# the vault entry, encrypted with OUR kms key
resource "aws_secretsmanager_secret" "admin" {
  name                    = "csv-api/admin-token"
  kms_key_id              = aws_kms_key.data.arn
  recovery_window_in_days = 0 # delete immediately on destroy (fine for practice, not prod)
}

# the actual secret value stored in the vault
resource "aws_secretsmanager_secret_version" "admin" {
  secret_id     = aws_secretsmanager_secret.admin.id
  secret_string = jsonencode({ token = random_password.admin_token.result })
}