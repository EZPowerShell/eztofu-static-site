data "aws_route53_zone" "this" {
  count = local.route53_zone_lookup ? 1 : 0

  name         = coalesce(var.route53_zone_name, var.domain_name)
  private_zone = false
}

data "aws_iam_policy_document" "bucket" {
  statement {
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.this.arn}/*"]

    condition {
      test     = "StringEquals"
      values   = [aws_cloudfront_distribution.this.arn]
      variable = "AWS:SourceArn"
    }

    principals {
      identifiers = ["cloudfront.amazonaws.com"]
      type        = "Service"
    }
  }
}

data "archive_file" "traffic_shutoff" {
  count = var.traffic_shutoff_enabled ? 1 : 0

  # Named per site so module instances sharing this directory don't overwrite each other
  output_path = "${path.module}/build/${local.traffic_shutoff_name}.zip"
  source_file = "${path.module}/lambda/traffic_shutoff.py"
  type        = "zip"
}

data "aws_iam_policy_document" "traffic_shutoff_trust" {
  count = var.traffic_shutoff_enabled ? 1 : 0

  statement {
    actions = ["sts:AssumeRole"]

    principals {
      identifiers = ["lambda.amazonaws.com"]
      type        = "Service"
    }
  }
}

data "aws_iam_policy_document" "traffic_shutoff" {
  count = var.traffic_shutoff_enabled ? 1 : 0

  statement {
    actions   = ["cloudfront:GetDistributionConfig", "cloudfront:UpdateDistribution"]
    resources = [aws_cloudfront_distribution.this.arn]
  }

  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.traffic_shutoff[0].arn}:*"]
  }

  statement {
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.traffic_shutoff[0].arn]
  }

  # Updating a distribution with a web ACL also needs permission to read the ACL
  dynamic "statement" {
    for_each = var.cloudfront_web_acl_id == null ? [] : [var.cloudfront_web_acl_id]

    content {
      actions   = ["wafv2:GetWebACL"]
      resources = [statement.value]
    }
  }
}
