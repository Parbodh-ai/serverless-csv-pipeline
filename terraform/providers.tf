terraform {
  required_providers {
    aws     = { source = "hashicorp/aws", version = ">= 5.0" }
    archive = { source = "hashicorp/archive" }
    random  = { source = "hashicorp/random" }
  }
}

# ONE switch: var.target = "floci" (local emulator, default) or "aws" (real account)
locals {
  is_floci = var.target == "floci"

  common_tags = {
    Project     = "csv-pipeline"
    Environment = local.is_floci ? "lab" : "aws-demo"
    ManagedBy   = "terraform"
    CostCenter  = "learning"
  }
}

# main region
provider "aws" {
  region = var.region

  default_tags {
    tags = local.common_tags
  }

  # floci: fake keys. real AWS: log in with your named profile instead
  profile    = local.is_floci ? null : var.aws_profile
  access_key = local.is_floci ? "test" : null
  secret_key = local.is_floci ? "test" : null

  # safety lock: on real AWS, refuse to touch any account except ours
  allowed_account_ids = local.is_floci ? null : [var.aws_account_id]

  # these shortcuts only make sense for the emulator
  skip_credentials_validation = local.is_floci
  skip_requesting_account_id  = local.is_floci
  skip_metadata_api_check     = local.is_floci
  s3_use_path_style           = local.is_floci

  # floci only: send every service to localhost:4566. real AWS: no endpoints block at all
  dynamic "endpoints" {
    for_each = local.is_floci ? [1] : []
    content {
      ec2            = var.floci_endpoint
      s3             = var.floci_endpoint
      dynamodb       = var.floci_endpoint
      sqs            = var.floci_endpoint
      lambda         = var.floci_endpoint
      iam            = var.floci_endpoint
      sts            = var.floci_endpoint
      apigatewayv2   = var.floci_endpoint
      kms            = var.floci_endpoint
      secretsmanager = var.floci_endpoint
      ssm            = var.floci_endpoint
      cognitoidp     = var.floci_endpoint
      cloudwatch     = var.floci_endpoint
      logs           = var.floci_endpoint
      sns            = var.floci_endpoint
      events         = var.floci_endpoint
      cloudtrail     = var.floci_endpoint
      ecr            = var.floci_endpoint
      ecs            = var.floci_endpoint
      elbv2          = var.floci_endpoint
      rds            = var.floci_endpoint
      appautoscaling = var.floci_endpoint
      autoscaling    = var.floci_endpoint
      cloudfront     = var.floci_endpoint
      route53        = var.floci_endpoint
      acm            = var.floci_endpoint
      wafv2          = var.floci_endpoint
      backup         = var.floci_endpoint
      budgets        = var.floci_endpoint
    }
  }
}

# disaster-recovery region: same switch, different region
provider "aws" {
  alias  = "dr"
  region = var.dr_region

  default_tags {
    tags = local.common_tags
  }

  profile             = local.is_floci ? null : var.aws_profile
  access_key          = local.is_floci ? "test" : null
  secret_key          = local.is_floci ? "test" : null
  allowed_account_ids = local.is_floci ? null : [var.aws_account_id]

  skip_credentials_validation = local.is_floci
  skip_requesting_account_id  = local.is_floci
  skip_metadata_api_check     = local.is_floci
  s3_use_path_style           = local.is_floci

  dynamic "endpoints" {
    for_each = local.is_floci ? [1] : []
    content {
      s3  = var.floci_endpoint
      kms = var.floci_endpoint
      iam = var.floci_endpoint
      sts = var.floci_endpoint
    }
  }
}
# CloudFront's WAF and certificates MUST live in us-east-1, whatever region the app runs in
provider "aws" {
  alias  = "edge"
  region = "us-east-1"

  default_tags {
    tags = local.common_tags
  }

  profile             = local.is_floci ? null : var.aws_profile
  access_key          = local.is_floci ? "test" : null
  secret_key          = local.is_floci ? "test" : null
  allowed_account_ids = local.is_floci ? null : [var.aws_account_id]

  skip_credentials_validation = local.is_floci
  skip_requesting_account_id  = local.is_floci
  skip_metadata_api_check     = local.is_floci

  dynamic "endpoints" {
    for_each = local.is_floci ? [1] : []
    content {
      wafv2 = var.floci_endpoint
      acm   = var.floci_endpoint
      sts   = var.floci_endpoint
    }
  }
}