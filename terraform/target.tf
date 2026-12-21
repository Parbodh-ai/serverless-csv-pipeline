# values that differ between floci and real AWS (the switch itself is in providers.tf)
locals {
  # lambdas + ECS: on floci talk to the emulator. on real AWS "" = use the normal AWS endpoints
  lambda_endpoint = local.is_floci ? var.lambda_endpoint : ""
  public_endpoint = local.is_floci ? var.floci_endpoint : ""

  # who issues the login tickets (JWTs) our API checks
  cognito_issuer_base = local.is_floci ? var.cognito_issuer_base : "https://cognito-idp.${var.region}.amazonaws.com"

  # EC2 image: floci accepts a fake id, real AWS needs the real latest Amazon Linux 2023
  ami_id = local.is_floci ? "ami-amazonlinux2023" : data.aws_ami.al2023[0].id
}

# newest Amazon-owned Amazon Linux 2023 image (SSM lookup is blocked by the Free plan SCP)
data "aws_ami" "al2023" {
  count       = local.is_floci ? 0 : 1
  most_recent = true
  owners      = ["amazon"] # only images published by Amazon itself, never a stranger's look-alike

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-kernel-*-x86_64"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}
locals {
  # S3 bucket names are GLOBAL across all AWS customers. on real AWS add our account id so ours are unique
  name_suffix = local.is_floci ? "" : "-${data.aws_caller_identity.me.account_id}"
}