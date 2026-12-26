# -----------------------------------------------------------------------------
# Static site hosting with S3, CloudFront, ACM and Route 53
# -----------------------------------------------------------------------------

# -----------------------------------------------------------------------------
# S3 origin
# -----------------------------------------------------------------------------

resource "aws_s3_bucket" "this" {
  bucket        = local.bucket_name
  force_destroy = var.bucket_force_destroy
  tags          = var.tags
}

# CloudFront reads the bucket through OAC, so nothing needs public access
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

# Once versioning has been on, S3 can only suspend it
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

  # A certificate can't be deleted while CloudFront is using it, so create the replacement first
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

  # ACM reuses the same record when a hostname's certificate is replaced, so it may already exist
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
  depends_on = [time_sleep.cloudfront_free_plan]

  aliases             = local.domain_hostnames
  comment             = coalesce(var.cloudfront_comment, var.domain_name)
  default_root_object = var.cloudfront_default_root_object
  enabled             = true
  http_version        = var.cloudfront_http_version
  is_ipv6_enabled     = var.cloudfront_ipv6_enabled
  price_class         = var.cloudfront_price_class
  tags                = var.tags
  web_acl_id          = local.cloudfront_web_acl_arn

  # S3 returns 403, not 404, for missing keys because the bucket policy doesn't allow s3:ListBucket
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
# CloudFront Free plan
# The plan needs a web ACL. AWS won't let the distribution drop it, or be deleted, until
# the subscription is cancelled. The WAF and pricing plan APIs are both in us-east-1.
# -----------------------------------------------------------------------------

resource "aws_wafv2_web_acl" "cloudfront_free_plan" {
  count    = var.cloudfront_free_plan_enabled ? 1 : 0
  provider = aws.us_east_1

  lifecycle {
    # When the plan is turned off, detach the web ACL from the distribution before deleting it
    create_before_destroy = true
    # A new name means a new web ACL, which AWS won't let a subscribed distribution switch to
    ignore_changes = [name]
  }

  name        = local.cloudfront_free_plan_name
  description = "CloudFront Free plan protections for ${var.domain_name}"
  scope       = "CLOUDFRONT"
  tags        = var.tags

  default_action {
    allow {}
  }

  # The Free plan allows 5 rules
  rule {
    name     = "rate-limit"
    priority = 0

    action {
      block {}
    }

    statement {
      rate_based_statement {
        aggregate_key_type    = "IP"
        evaluation_window_sec = 300
        limit                 = var.cloudfront_free_plan_rate_limit
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "rate-limit"
      sampled_requests_enabled   = true
    }
  }

  dynamic "rule" {
    for_each = local.cloudfront_free_plan_managed_rules

    content {
      name     = rule.value
      priority = rule.key + 1

      override_action {
        none {}
      }

      statement {
        managed_rule_group_statement {
          name        = rule.value
          vendor_name = "AWS"
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = rule.value
        sampled_requests_enabled   = true
      }
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = local.cloudfront_free_plan_name
    sampled_requests_enabled   = true
  }
}

# Sits between the distribution and the subscription so that turning the plan off cancels the
# subscription, waits for AWS to release the distribution, and only then updates it
resource "time_sleep" "cloudfront_free_plan" {
  count = var.cloudfront_free_plan_enabled ? 1 : 0

  destroy_duration = "5m"
}

resource "aws_pricingplanmanager_subscription" "cloudfront_free_plan" {
  count    = var.cloudfront_free_plan_enabled ? 1 : 0
  provider = aws.us_east_1

  depends_on = [time_sleep.cloudfront_free_plan]

  plan_family = "CloudFront"
  plan_tier   = "FREE"
  resource_arns = [
    aws_cloudfront_distribution.this.arn,
    aws_wafv2_web_acl.cloudfront_free_plan[0].arn,
  ]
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

# -----------------------------------------------------------------------------
# Traffic shutoff
# When an alarm fires, Lambda disables the distribution and SNS sends an email.
# Uses us-east-1 because CloudFront only publishes metrics there.
# -----------------------------------------------------------------------------

resource "aws_sns_topic" "traffic_shutoff" {
  count    = var.traffic_shutoff_enabled ? 1 : 0
  provider = aws.us_east_1

  name = local.traffic_shutoff_name
  tags = var.tags
}

resource "aws_sns_topic_subscription" "traffic_shutoff" {
  count    = var.traffic_shutoff_enabled ? 1 : 0
  provider = aws.us_east_1

  endpoint  = var.traffic_shutoff_email
  protocol  = "email"
  topic_arn = aws_sns_topic.traffic_shutoff[0].arn
}

resource "aws_iam_role" "traffic_shutoff" {
  count = var.traffic_shutoff_enabled ? 1 : 0

  name               = local.traffic_shutoff_name
  assume_role_policy = data.aws_iam_policy_document.traffic_shutoff_trust[0].json
  tags               = var.tags
}

resource "aws_iam_role_policy" "traffic_shutoff" {
  count = var.traffic_shutoff_enabled ? 1 : 0

  name   = "traffic-shutoff"
  policy = data.aws_iam_policy_document.traffic_shutoff[0].json
  role   = aws_iam_role.traffic_shutoff[0].id
}

# If Lambda creates the log group itself, the logs never expire
resource "aws_cloudwatch_log_group" "traffic_shutoff" {
  count    = var.traffic_shutoff_enabled ? 1 : 0
  provider = aws.us_east_1

  name              = "/aws/lambda/${local.traffic_shutoff_name}"
  retention_in_days = 30
  tags              = var.tags
}

resource "aws_lambda_function" "traffic_shutoff" {
  count    = var.traffic_shutoff_enabled ? 1 : 0
  provider = aws.us_east_1

  depends_on = [
    aws_cloudwatch_log_group.traffic_shutoff,
    aws_iam_role_policy.traffic_shutoff,
  ]

  function_name    = local.traffic_shutoff_name
  architectures    = ["arm64"]
  description      = "Disables the CloudFront distribution for ${var.domain_name} when a traffic alarm fires"
  filename         = data.archive_file.traffic_shutoff[0].output_path
  handler          = "traffic_shutoff.handler"
  role             = aws_iam_role.traffic_shutoff[0].arn
  runtime          = "python3.13"
  source_code_hash = data.archive_file.traffic_shutoff[0].output_base64sha256
  tags             = var.tags
  timeout          = 60

  environment {
    variables = {
      DISTRIBUTION_ID = aws_cloudfront_distribution.this.id
      SITE            = var.domain_name
      TOPIC_ARN       = aws_sns_topic.traffic_shutoff[0].arn
    }
  }
}

resource "aws_lambda_permission" "traffic_shutoff" {
  for_each = local.traffic_shutoff_alarms
  provider = aws.us_east_1

  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.traffic_shutoff[0].function_name
  principal     = "lambda.alarms.cloudwatch.amazonaws.com"
  source_arn    = aws_cloudwatch_metric_alarm.traffic_shutoff[each.key].arn
  statement_id  = "alarm-${each.key}"
}

resource "aws_cloudwatch_metric_alarm" "traffic_shutoff" {
  for_each = local.traffic_shutoff_alarms
  provider = aws.us_east_1

  alarm_name        = "${local.traffic_shutoff_name}-${each.key}"
  alarm_description = "Shuts off ${var.domain_name}: more than ${each.value.threshold} ${each.key} in 5 minutes"
  # Alert the topic directly as well, so an email still goes out if the function fails
  alarm_actions = [
    aws_lambda_function.traffic_shutoff[0].arn,
    aws_sns_topic.traffic_shutoff[0].arn,
  ]
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = each.value.metric_name
  namespace           = "AWS/CloudFront"
  period              = 300
  statistic           = "Sum"
  tags                = var.tags
  threshold           = each.value.threshold
  treat_missing_data  = "notBreaching"

  dimensions = {
    DistributionId = aws_cloudfront_distribution.this.id
    Region         = "Global"
  }
}
