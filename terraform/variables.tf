variable "region" {
  default = "us-east-1"
}

variable "floci_endpoint" {
  description = "where terraform talks to floci from my laptop"
  default     = "http://localhost:4566"
}

variable "lambda_endpoint" {
  description = "where the lambdas talk to floci from inside docker"
  default     = "http://host.docker.internal:4566"
}

variable "max_retries" {
  description = "how many times a bad file is tried before going to the DLQ"
  default     = 3
}

variable "cognito_issuer_base" {
  description = "floci: http://localhost:4566 | real AWS: https://cognito-idp.us-east-1.amazonaws.com"
  default     = "http://localhost:4566"
}

variable "enable_api_auth" {
  description = "true on real AWS. false on floci (its JWT authorizer rejects valid tokens)"
  default     = false
}

variable "alert_email" {
  description = "email for alerts on real AWS. leave empty on floci (it can't send email)"
  default     = ""
}

variable "cleanup_schedule" {
  description = "when the cleanup runs. cron is in UTC: 2am UTC = 7:30am IST"
  default     = "cron(0 2 * * ? *)"
}

variable "cleanup_max_age_hours" {
  description = "files older than this get deleted"
  default     = 168 # 7 days
}

variable "vpc_cidr" {
  description = "address range for the whole VPC"
  default     = "10.0.0.0/16"
}

variable "azs" {
  description = "two availability zones = survives one data centre going down"
  default     = ["us-east-1a", "us-east-1b"]
}

variable "enable_nat" {
  description = "NAT gateway costs ~$32/month on real AWS. off: we use VPC endpoints instead"
  default     = false
}

variable "dashboard_image_tag" {
  description = "which image version ECS runs (immutable tag in ECR)"
  default     = "v2"
}

variable "dashboard_count" {
  description = "how many copies of the dashboard to keep running"
  default     = 2
}

variable "db_multi_az" {
  description = "standby copy in a 2nd AZ for automatic failover. doubles the DB cost on real AWS"
  default     = false
}

variable "dashboard_min" {
  description = "never fewer than this (2 = one per AZ, survives an AZ failure)"
  default     = 2
}

variable "dashboard_max" {
  description = "never more than this (cost cap)"
  default     = 6
}

variable "ssh_public_key_path" {
  description = "public half of your SSH key (the private half never leaves your laptop)"
  default     = "~/.ssh/floci_ec2.pub"
}

variable "ssh_allowed_cidr" {
  description = "who may SSH in. real AWS: your own IP/32 only, NEVER 0.0.0.0/0"
  default     = "0.0.0.0/0"
}

variable "domain_name" {
  description = "root domain. example.com is reserved for demos; use a domain you own on real AWS"
  type        = string
  default     = "example.com"
}

variable "budget_email" {
  description = "who gets budget alerts. change to your real email on real AWS"
  type        = string
  default     = "you@example.com"
}

variable "target" {
  description = "floci = local emulator (default, also used by CI) | aws = real AWS account"
  type        = string
  default     = "floci"

  validation {
    condition     = contains(["floci", "aws"], var.target)
    error_message = "target must be \"floci\" or \"aws\"."
  }
}

variable "aws_profile" {
  description = "real AWS only: which ~/.aws profile to log in with"
  type        = string
  default     = "csv-lab"
}

variable "aws_account_id" {
  description = "real AWS only: Terraform refuses to run against any other account"
  type        = string
  default     = ""
}

variable "dr_region" {
  description = "second region for disaster recovery copies"
  type        = string
  default     = "us-west-2"
}
variable "enable_custom_domain" {
  description = "null = automatic (on for floci, off for real AWS). set true only for a domain you OWN"
  type        = bool
  default     = null
}
variable "db_backup_retention_days" {
  description = "RDS automatic backups. 7 on floci; the AWS Free plan only allows a short period"
  type        = number
  default     = 7
}
