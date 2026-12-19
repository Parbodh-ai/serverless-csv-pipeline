# Route 53 = phone book, ACM = the site's ID card for HTTPS

locals {
  app_domain = "app.${var.domain_name}"
}

resource "aws_route53_zone" "main" {
  name = var.domain_name
}

# certificate for CloudFront MUST be in us-east-1 (we already are)
resource "aws_acm_certificate" "site" {
  domain_name       = local.app_domain
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true # new cert ready before old one is removed = no downtime
  }
}

# ACM says "put this record in your DNS to prove you own the domain"; we do it automatically
resource "aws_route53_record" "cert_validation" {
  for_each = {
    for o in aws_acm_certificate.site.domain_validation_options : o.domain_name => {
      name   = o.resource_record_name
      type   = o.resource_record_type
      record = o.resource_record_value
    }
  }

  zone_id         = aws_route53_zone.main.zone_id
  name            = each.value.name
  type            = each.value.type
  records         = [each.value.record]
  ttl             = 60
  allow_overwrite = true
}

# waits until ACM says ISSUED
resource "aws_acm_certificate_validation" "site" {
  certificate_arn         = aws_acm_certificate.site.arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]

  timeouts {
    create = "5m" # fail fast instead of hanging for an hour if validation never happens
  }
}

# app.example.com -> CloudFront (alias record: free, and works at any level of the domain)
resource "aws_route53_record" "app_a" {
  zone_id = aws_route53_zone.main.zone_id
  name    = local.app_domain
  type    = "A"

  alias {
    name                   = aws_cloudfront_distribution.frontend.domain_name
    zone_id                = aws_cloudfront_distribution.frontend.hosted_zone_id
    evaluate_target_health = false
  }
}

resource "aws_route53_record" "app_aaaa" {
  zone_id = aws_route53_zone.main.zone_id
  name    = local.app_domain
  type    = "AAAA"

  alias {
    name                   = aws_cloudfront_distribution.frontend.domain_name
    zone_id                = aws_cloudfront_distribution.frontend.hosted_zone_id
    evaluate_target_health = false
  }
}