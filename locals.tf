locals {
  bucket_name = coalesce(var.bucket_name, var.domain_name)

  certificate_arn = (
    local.certificate_create
    ? one(aws_acm_certificate_validation.this[*].certificate_arn)
    : var.certificate_arn
  )
  certificate_create = var.certificate_arn == null
  certificate_validation = {
    for dvo in flatten(aws_acm_certificate.this[*].domain_validation_options) : dvo.domain_name => dvo
  }

  cloudfront_error_codes = var.cloudfront_error_page_path == null ? [] : [403, 404]
  # The same three rule groups as CloudFront's one-click WAF protections
  cloudfront_free_plan_managed_rules = [
    "AWSManagedRulesAmazonIpReputationList",
    "AWSManagedRulesCommonRuleSet",
    "AWSManagedRulesKnownBadInputsRuleSet",
  ]
  # Web ACL names can't contain dots and are limited to 128 characters
  cloudfront_free_plan_name = "${substr(replace(var.domain_name, ".", "-"), 0, 118)}-free-plan"
  cloudfront_web_acl_arn = (
    var.cloudfront_free_plan_enabled
    ? one(aws_wafv2_web_acl.cloudfront_free_plan[*].arn)
    : var.cloudfront_web_acl_id
  )

  domain_aliases   = var.domain_aliases == null ? ["www.${var.domain_name}"] : var.domain_aliases
  domain_hostnames = concat([var.domain_name], local.domain_aliases)

  route53_record_types = var.cloudfront_ipv6_enabled ? ["A", "AAAA"] : ["A"]
  route53_records = var.route53_records_enabled ? {
    for pair in setproduct(local.domain_hostnames, local.route53_record_types) :
    "${pair[0]}-${pair[1]}" => { name = pair[0], type = pair[1] }
  } : {}

  route53_zone_id = var.route53_zone_id != null ? var.route53_zone_id : one(data.aws_route53_zone.this[*].zone_id)
  # The zone is only needed to validate a module-created certificate or to write site records
  route53_zone_lookup = var.route53_zone_id == null && (local.certificate_create || var.route53_records_enabled)

  traffic_shutoff_alarms = var.traffic_shutoff_enabled ? {
    bytes    = { metric_name = "BytesDownloaded", threshold = var.traffic_shutoff_bytes_threshold }
    requests = { metric_name = "Requests", threshold = var.traffic_shutoff_requests_threshold }
  } : {}
  # Function names can't contain dots, and Lambda and IAM names are limited to 64 characters
  traffic_shutoff_name = "${substr(replace(var.domain_name, ".", "-"), 0, 48)}-traffic-shutoff"
}
