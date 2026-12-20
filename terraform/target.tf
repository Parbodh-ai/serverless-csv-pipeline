# values that differ between floci and real AWS (the switch itself is in providers.tf)
locals {
  # lambdas + ECS: on floci talk to the emulator. on real AWS "" = use the normal AWS endpoints
  lambda_endpoint = local.is_floci ? var.lambda_endpoint : ""
  public_endpoint = local.is_floci ? var.floci_endpoint : ""

  # who issues the login tickets (JWTs) our API checks
  cognito_issuer_base = local.is_floci ? var.cognito_issuer_base : "https://cognito-idp.${var.region}.amazonaws.com"

  # EC2 image: floci accepts a fake id, real AWS needs the real latest Amazon Linux 2023
  ami_id = local.is_floci ? "ami-amazonlinux2023" : data.aws_ssm_parameter.al2023[0].insecure_value
}

# AWS publishes the latest AMI id as a public SSM parameter - no hard-coded ids that go stale
data "aws_ssm_parameter" "al2023" {
  count = local.is_floci ? 0 : 1
  name  = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}
locals {
  # S3 bucket names are GLOBAL across all AWS customers. on real AWS add our account id so ours are unique
  name_suffix = local.is_floci ? "" : "-${data.aws_caller_identity.me.account_id}"
}