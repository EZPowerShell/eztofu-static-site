# -----------------------------------------------------------------------------
# eztofu-static-site — static site hosting (S3 + CloudFront + ACM + Route 53)
# -----------------------------------------------------------------------------

# -----------------------------------------------------------------------------
# S3 origin
# -----------------------------------------------------------------------------

resource "aws_s3_bucket" "this" {
  bucket        = local.bucket_name
  force_destroy = var.bucket_force_destroy
  tags          = var.tags
}

# Content is only reachable through CloudFront; the bucket itself is never public
resource "aws_s3_bucket_public_access_block" "this" {
  bucket = aws_s3_bucket.this.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_policy" "this" {
  depends_on = [aws_s3_bucket_public_access_block.this]

  bucket = aws_s3_bucket.this.id
  policy = data.aws_iam_policy_document.bucket.json
}

# Suspended rather than removed when disabled, because S3 cannot un-version a bucket
resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id

  versioning_configuration {
    status = var.bucket_versioning_enabled ? "Enabled" : "Suspended"
  }
}

# -----------------------------------------------------------------------------
# TLS certificate
# -----------------------------------------------------------------------------

resource "aws_acm_certificate" "this" {
  count    = local.certificate_create ? 1 : 0
  provider = aws.us_east_1

  # CloudFront must always reference an issued certificate, so the replacement is issued first
  lifecycle {
    create_before_destroy = true
  }

  domain_name               = var.domain_name
  key_algorithm             = var.certificate_key_algorithm
  subject_alternative_names = local.domain_aliases
  tags                      = var.tags
  validation_method         = "DNS"
}

# Keyed by hostname because validation options are unknown until the certificate exists
resource "aws_route53_record" "certificate_validation" {
  for_each = local.certificate_create ? toset(local.domain_hostnames) : toset([])

  # Records stay in place across certificate replacements so renewal keeps working
  allow_overwrite = true
  name            = local.certificate_validation[each.key].resource_record_name
  records         = [local.certificate_validation[each.key].resource_record_value]
  ttl             = 300
  type            = local.certificate_validation[each.key].resource_record_type
  zone_id         = local.route53_zone_id
}

resource "aws_acm_certificate_validation" "this" {
  count    = local.certificate_create ? 1 : 0
  provider = aws.us_east_1

  certificate_arn         = aws_acm_certificate.this[0].arn
  validation_record_fqdns = [for record in aws_route53_record.certificate_validation : record.fqdn]
}

# -----------------------------------------------------------------------------
# CloudFront
# -----------------------------------------------------------------------------

resource "aws_cloudfront_origin_access_control" "this" {
  name                              = local.bucket_name
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "this" {
  aliases             = local.domain_hostnames
  comment             = coalesce(var.cloudfront_comment, var.domain_name)
  default_root_object = var.cloudfront_default_root_object
  enabled             = true
  http_version        = var.cloudfront_http_version
  is_ipv6_enabled     = var.cloudfront_ipv6_enabled
  price_class         = var.cloudfront_price_class
  tags                = var.tags
  web_acl_id          = var.cloudfront_web_acl_id

  # S3 returns 403, not 404, for missing keys because OAC has no s3:ListBucket
  dynamic "custom_error_response" {
    for_each = local.cloudfront_error_codes

    content {
      error_caching_min_ttl = var.cloudfront_error_caching_min_ttl
      error_code            = custom_error_response.value
      response_code         = var.cloudfront_error_response_code
      response_page_path    = var.cloudfront_error_page_path
    }
  }

  default_cache_behavior {
    allowed_methods            = ["GET", "HEAD"]
    cache_policy_id            = var.cloudfront_cache_policy_id
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    response_headers_policy_id = var.cloudfront_response_headers_policy_id
    target_origin_id           = aws_s3_bucket.this.bucket_regional_domain_name
    viewer_protocol_policy     = var.cloudfront_viewer_protocol_policy
  }

  origin {
    domain_name              = aws_s3_bucket.this.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.this.id
    origin_id                = aws_s3_bucket.this.bucket_regional_domain_name
  }

  restrictions {
    geo_restriction {
      locations        = var.cloudfront_geo_restriction_locations
      restriction_type = var.cloudfront_geo_restriction_type
    }
  }

  viewer_certificate {
    acm_certificate_arn      = local.certificate_arn
    minimum_protocol_version = var.cloudfront_minimum_protocol_version
    ssl_support_method       = "sni-only"
  }
}

# -----------------------------------------------------------------------------
# DNS
# -----------------------------------------------------------------------------

resource "aws_route53_record" "site" {
  for_each = local.route53_records

  name    = each.value.name
  type    = each.value.type
  zone_id = local.route53_zone_id

  alias {
    evaluate_target_health = false
    name                   = aws_cloudfront_distribution.this.domain_name
    zone_id                = aws_cloudfront_distribution.this.hosted_zone_id
  }
}
