terraform {
  required_providers {
    aws     = { source = "hashicorp/aws", version = ">= 5.0" }
    archive = { source = "hashicorp/archive" }
    random  = { source = "hashicorp/random" }
  }
}

# point everything at floci with fake creds
# for real AWS you'd delete the endpoints block + fake keys, rest stays same
provider "aws" {
  default_tags {
    tags = {
      Project     = "csv-pipeline"
      Environment = "lab"
      ManagedBy   = "terraform"
      CostCenter  = "learning"
    }
  }
  region                      = var.region
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  s3_use_path_style           = true

  endpoints {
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

# second provider for the disaster-recovery region
provider "aws" {
  default_tags {
    tags = {
      Project     = "csv-pipeline"
      Environment = "lab"
      ManagedBy   = "terraform"
      CostCenter  = "learning"
    }
  }
  alias                       = "dr"
  region                      = "us-west-2"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  s3_use_path_style           = true

  endpoints {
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
