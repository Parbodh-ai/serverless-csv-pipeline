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