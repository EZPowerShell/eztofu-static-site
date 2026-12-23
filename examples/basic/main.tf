# -----------------------------------------------------------------------------
# basic — eztofu-static-site with every optional input left at its default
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
}
