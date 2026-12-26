# Plans against a mocked AWS provider, so these need no credentials: tofu init && tofu test

mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{}"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::123456789012:role/example"
    }
  }
}

mock_provider "aws" {
  alias = "us_east_1"

  # The provider checks these are ARNs, and OpenTofu's mock values aren't
  mock_resource "aws_lambda_function" {
    defaults = {
      arn = "arn:aws:lambda:us-east-1:123456789012:function:example"
    }
  }

  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:123456789012:example"
    }
  }
}

variables {
  certificate_arn              = "arn:aws:acm:us-east-1:123456789012:certificate/example"
  cloudfront_free_plan_enabled = true
  domain_name                  = "example.com"
}

run "off_creates_nothing" {
  command = plan

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  variables {
    cloudfront_free_plan_enabled = false
  }

  assert {
    condition     = length(aws_wafv2_web_acl.cloudfront_free_plan) + length(aws_pricingplanmanager_subscription.cloudfront_free_plan) + length(time_sleep.cloudfront_free_plan) == 0
    error_message = "The plan is off, so none of its resources should exist."
  }

  assert {
    condition     = aws_cloudfront_distribution.this.web_acl_id == null
    error_message = "The distribution should have no web ACL by default."
  }
}

run "off_keeps_custom_settings" {
  command = plan

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  variables {
    cloudfront_cache_policy_id            = "11111111-2222-3333-4444-555555555555"
    cloudfront_free_plan_enabled          = false
    cloudfront_response_headers_policy_id = "11111111-2222-3333-4444-555555555555"
    cloudfront_web_acl_id                 = "arn:aws:wafv2:us-east-1:123456789012:global/webacl/example/example"
    domain_aliases                        = ["example.net"]
  }

  assert {
    condition     = aws_cloudfront_distribution.this.web_acl_id == var.cloudfront_web_acl_id
    error_message = "cloudfront_web_acl_id should still be attached when the plan is off."
  }
}

run "on_subscribes_to_free" {
  command = plan

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }


  assert {
    condition     = aws_pricingplanmanager_subscription.cloudfront_free_plan[0].plan_tier == "FREE"
    error_message = "The subscription must use the FREE tier."
  }

  assert {
    condition     = length(aws_wafv2_web_acl.cloudfront_free_plan[0].rule) <= 5
    error_message = "The Free plan allows 5 WAF rules."
  }
}

run "on_allows_supported_settings" {
  command = plan

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  variables {
    cloudfront_cache_policy_id            = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad"
    cloudfront_response_headers_policy_id = null
    domain_aliases                        = ["example.com", "www.blog.example.com"]
    domain_name                           = "blog.example.com"
    route53_zone_name                     = "example.com"
  }
}

run "rejects_other_web_acl" {
  command = plan

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  variables {
    cloudfront_web_acl_id = "arn:aws:wafv2:us-east-1:123456789012:global/webacl/example/example"
  }

  expect_failures = [var.cloudfront_free_plan_enabled]
}

run "rejects_traffic_shutoff" {
  command = plan

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  variables {
    traffic_shutoff_email   = "you@example.com"
    traffic_shutoff_enabled = true
  }

  expect_failures = [var.cloudfront_free_plan_enabled]
}

run "rejects_custom_cache_policy" {
  command = plan

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  variables {
    cloudfront_cache_policy_id = "11111111-2222-3333-4444-555555555555"
  }

  expect_failures = [var.cloudfront_free_plan_enabled]
}

run "rejects_custom_response_headers_policy" {
  command = plan

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  variables {
    cloudfront_response_headers_policy_id = "11111111-2222-3333-4444-555555555555"
  }

  expect_failures = [var.cloudfront_free_plan_enabled]
}

run "rejects_second_root_domain" {
  command = plan

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  variables {
    domain_aliases = ["www.example.net"]
  }

  expect_failures = [var.cloudfront_free_plan_enabled]
}

run "rejects_low_rate_limit" {
  command = plan

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  variables {
    cloudfront_free_plan_rate_limit = 9
  }

  expect_failures = [var.cloudfront_free_plan_rate_limit]
}
