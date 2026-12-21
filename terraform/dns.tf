# Route 53 = phone book, ACM = the site's ID card for HTTPS
# switch: on for floci, off on real AWS unless enable_custom_domain = true (needs a domain you OWN)

locals {
  app_domain    = "app.${var.domain_name}"
  custom_domain = var.enable_custom_domain != null ? var.enable_custom_domain : local.is_floci
}

resource "aws_route53_zone" "main" {
  count = local.custom_domain ? 1 : 0
  name  = var.domain_name
}

# certificate for CloudFront MUST be in us-east-1
resource "aws_acm_certificate" "site" {
  provider          = aws.edge
  count             = local.custom_domain ? 1 : 0
  domain_name       = local.app_domain
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true # new cert ready before old one is removed = no downtime
  }
}

# ACM says "put this record in your DNS to prove you own the domain"; we do it automatically
resource "aws_route53_record" "cert_validation" {
  for_each = {
    for o in flatten(aws_acm_certificate.site[*].domain_validation_options) : o.domain_name => {
      name   = o.resource_record_name
      type   = o.resource_record_type
      record = o.resource_record_value
    }
  }

  zone_id         = aws_route53_zone.main[0].zone_id
  name            = each.value.name
  type            = each.value.type
  records         = [each.value.record]
  ttl             = 60
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "site" {
  provider                = aws.edge
  count                   = local.custom_domain ? 1 : 0
  certificate_arn         = aws_acm_certificate.site[0].arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]

  timeouts {
    create = "5m"
  }
}

resource "aws_route53_record" "app_a" {
  count   = local.custom_domain ? 1 : 0
  zone_id = aws_route53_zone.main[0].zone_id
  name    = local.app_domain
  type    = "A"

  alias {
    name                   = aws_cloudfront_distribution.frontend.domain_name
    zone_id                = aws_cloudfront_distribution.frontend.hosted_zone_id
    evaluate_target_health = false
  }
}

resource "aws_route53_record" "app_aaaa" {
  count   = local.custom_domain ? 1 : 0
  zone_id = aws_route53_zone.main[0].zone_id
  name    = local.app_domain
  type    = "AAAA"

  alias {
    name                   = aws_cloudfront_distribution.frontend.domain_name
    zone_id                = aws_cloudfront_distribution.frontend.hosted_zone_id
    evaluate_target_health = false
  }
}

# "same thing, new address" - without these, adding count would destroy + recreate everything
moved {
  from = aws_route53_zone.main
  to   = aws_route53_zone.main[0]
}
moved {
  from = aws_acm_certificate.site
  to   = aws_acm_certificate.site[0]
}
moved {
  from = aws_acm_certificate_validation.site
  to   = aws_acm_certificate_validation.site[0]
}
moved {
  from = aws_route53_record.app_a
  to   = aws_route53_record.app_a[0]
}
moved {
  from = aws_route53_record.app_aaaa
  to   = aws_route53_record.app_aaaa[0]
}