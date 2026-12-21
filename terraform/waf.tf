# WAF = the bouncer in front of CloudFront. must be scope CLOUDFRONT + us-east-1.

resource "aws_wafv2_web_acl" "edge" {
  provider    = aws.edge
  name        = "csv-edge-acl"
  description = "managed protections + rate limit for the frontend"
  scope       = "CLOUDFRONT"

  default_action {
    allow {}
  }

  # 1. common web attacks (SQL injection, XSS, bad paths...)
  rule {
    name     = "aws-common"
    priority = 10
    override_action {
      none {} # enforce. on a live site: count {} first, check logs, then switch
    }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesCommonRuleSet"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "aws-common"
      sampled_requests_enabled   = true
    }
  }

  # 2. known exploit payloads (log4j ${jndi:...} etc.)
  rule {
    name     = "aws-known-bad-inputs"
    priority = 20
    override_action {
      none {}
    }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "aws-known-bad-inputs"
      sampled_requests_enabled   = true
    }
  }

  # 3. IPs AWS has seen attacking (bots, scanners)
  rule {
    name     = "aws-ip-reputation"
    priority = 30
    override_action {
      none {}
    }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesAmazonIpReputationList"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "aws-ip-reputation"
      sampled_requests_enabled   = true
    }
  }

  # 4. our own rule: max 500 requests per 5 minutes per IP
  rule {
    name     = "rate-limit-per-ip"
    priority = 40
    action {
      block {}
    }
    statement {
      rate_based_statement {
        limit              = 500
        aggregate_key_type = "IP"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "rate-limit-per-ip"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "csv-edge-acl"
    sampled_requests_enabled   = true
  }
}