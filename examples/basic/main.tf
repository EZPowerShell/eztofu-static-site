# -----------------------------------------------------------------------------
# Basic example: eztofu-static-site with the default settings
# -----------------------------------------------------------------------------

locals {
  domain_name = "example.com"
  region      = "us-east-2"

  tags = {
    ManagedBy = "opentofu"
    Site      = local.domain_name
  }
}

module "static_site" {
  source = "git::https://github.com/EZPowerShell/eztofu-static-site.git?ref=v0.1.0"

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  domain_name = local.domain_name

  # $0/month CloudFront and WAF with no overage charges. AWS allows 3 of these per account.
  # cloudfront_free_plan_enabled = true
}
