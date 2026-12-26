# eztofu-static-site

An OpenTofu and Terraform module for hosting a static website on AWS. Give it a
domain name and it sets up a private S3 bucket, a CloudFront distribution, an ACM
certificate and the Route 53 records for your domain.

![Visitors reach CloudFront over HTTPS using Route 53 DNS and an ACM certificate. CloudFront reads the site from a private S3 bucket. An optional traffic shutoff uses CloudWatch alarms and Lambda to disable CloudFront, and SNS to email you.](docs/architecture.drawio.svg)

To edit the diagram, open [`docs/architecture.drawio.svg`](docs/architecture.drawio.svg)
in [draw.io](https://app.diagrams.net).

## Usage

```hcl
provider "aws" {
  region = "us-east-2"
}

# CloudFront only accepts certificates from us-east-1
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
}

module "static_site" {
  source = "git::https://github.com/EZPowerShell/eztofu-static-site.git?ref=v0.1.0"

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  domain_name = "example.com"
}
```

This serves `https://example.com` and `https://www.example.com`. The bucket is
created in your default provider's region. Upload your site to it with:

```
aws s3 sync ./site s3://<bucket_name>/ --delete
```

The `providers` block is always required. If your default provider is already in
us-east-1, pass `aws.us_east_1 = aws`.

See [`examples/basic`](examples/basic) for a complete example with a starter site and
a GitHub Actions workflow that publishes it.

## Prerequisites

1. **OpenTofu or Terraform 1.10 or later**, with version 5.76 or later of the
   AWS provider. Version 6 is not supported yet.
2. **A public Route 53 hosted zone for the domain.** Set the name servers at your
   registrar to the zone's four `NS` values before the first apply. ACM validates the
   certificate through this zone, so the apply waits up to 75 minutes for DNS to work.
   You don't need a zone if you pass `certificate_arn` and set
   `route53_records_enabled = false`.
3. **A globally unique bucket name.** The default is your domain name. If that's
   taken, set `bucket_name`.
4. **IAM permissions for whoever runs `tofu apply`**:

   | Service | Actions |
   |---|---|
   | S3 | `s3:CreateBucket`, `s3:DeleteBucket`, `s3:Get*`, `s3:List*`, `s3:PutBucketPolicy`, `s3:DeleteBucketPolicy`, `s3:PutBucketPublicAccessBlock`, `s3:PutBucketVersioning`, `s3:PutBucketTagging`; with `bucket_force_destroy` also `s3:DeleteObject`, `s3:DeleteObjectVersion` |
   | CloudFront | `cloudfront:CreateDistribution`, `cloudfront:UpdateDistribution`, `cloudfront:DeleteDistribution`, `cloudfront:GetDistribution`, `cloudfront:TagResource`, `cloudfront:UntagResource`, `cloudfront:ListTagsForResource`, `cloudfront:CreateOriginAccessControl`, `cloudfront:GetOriginAccessControl`, `cloudfront:UpdateOriginAccessControl`, `cloudfront:DeleteOriginAccessControl` |
   | ACM (us-east-1) | `acm:RequestCertificate`, `acm:DescribeCertificate`, `acm:DeleteCertificate`, `acm:AddTagsToCertificate`, `acm:RemoveTagsFromCertificate`, `acm:ListTagsForCertificate` |
   | Route 53 | `route53:ListHostedZones`, `route53:ListHostedZonesByName`, `route53:GetHostedZone`, `route53:ListResourceRecordSets`, `route53:ChangeResourceRecordSets`, `route53:GetChange`, `route53:ListTagsForResource` |
   | WAF (optional) | `wafv2:GetWebACL` when `cloudfront_web_acl_id` is set |
   | Traffic shutoff (optional) | Create, read, update, tag and delete on the `<site>-traffic-shutoff` SNS topic, IAM role (plus `iam:PassRole`), Lambda function, log group and CloudWatch alarms |

   Limit the S3 actions to the site bucket, and `route53:ChangeResourceRecordSets`
   to the site's hosted zone. `s3:Get*` on `*` can also read your state files.

5. **For automated deploys only**: an IAM role your CI can assume, with
   `s3:PutObject`, `s3:DeleteObject` and `s3:ListBucket` on the bucket and
   `cloudfront:CreateInvalidation` on the distribution. See
   [`examples/basic`](examples/basic) for a GitHub Actions setup.

## Configuration

Only `domain_name` is required. A few of the optional settings:

```hcl
module "static_site" {
  source = "git::https://github.com/EZPowerShell/eztofu-static-site.git?ref=v0.1.0"

  providers = {
    aws           = aws
    aws.us_east_1 = aws.us_east_1
  }

  domain_name    = "example.com"
  domain_aliases = ["www.example.com", "shop.example.com"]

  # Reuse an existing certificate instead of creating one
  certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/..."

  # Only serve visitors in the US and Canada
  cloudfront_geo_restriction_locations = ["US", "CA"]
  cloudfront_geo_restriction_type      = "whitelist"

  # Take the site offline and email you if traffic spikes
  traffic_shutoff_email   = "you@example.com"
  traffic_shutoff_enabled = true

  tags = {
    Project = "my-site"
  }
}
```

### Common scenarios

| Goal | Set |
|---|---|
| Serve only the bare domain, no `www` | `domain_aliases = []` |
| Site on a subdomain (`blog.example.com`) | `domain_name = "blog.example.com"`, `domain_aliases = []`, `route53_zone_name = "example.com"` |
| Use a specific hosted zone and skip the lookup | `route53_zone_id = "Z..."` |
| DNS hosted outside Route 53 | `certificate_arn = "..."`, `route53_records_enabled = false`, then CNAME your hostnames to the `cloudfront_domain_name` output |
| Single-page app that routes every path to `index.html` | `cloudfront_error_page_path = "/index.html"`, `cloudfront_error_response_code = 200` |
| Lowest cost, with edge locations in North America and Europe only | default (`PriceClass_100`) |
| Faster for visitors worldwide | `cloudfront_price_class = "PriceClass_All"` |
| Limit the cost of a traffic flood | `traffic_shutoff_enabled = true`, `traffic_shutoff_email = "you@example.com"` ([details](#traffic-shutoff)) |
| Get an email when CloudFront starts costing money | Call [`modules/cloudfront-budget`](modules/cloudfront-budget) once per account |
| No security headers | `cloudfront_response_headers_policy_id = null` |

### Traffic shutoff

Pay-as-you-go CloudFront has no spending cap. Set `traffic_shutoff_enabled = true` to
take the site offline and get an email when bytes or requests pass a threshold within
5 minutes.

- **Confirm the subscription.** AWS emails you a link after the first apply, and you
  won't get alerts until you click it. The shutoff works either way.
- **It is not instant.** It takes roughly 5-15 minutes, and you still pay for traffic
  served in that time.
- **The site stays offline until you bring it back.** Enable the distribution in the
  CloudFront console or run a new apply. Any apply re-enables it, so pause automated applies during an attack.
- **Anyone able to send enough traffic can take the site offline.** Use a WAF rate limit
  or a CloudFront flat-rate plan instead if the site must stay up.
- **It misses slow floods** that stay under the thresholds. Add the
  [`cloudfront-budget`](modules/cloudfront-budget) module once per account to catch those.
- **You pay for two CloudWatch alarms per site.** The Lambda function and emails cost
  next to nothing.

To test it, run this with your own alarm name. It takes the site offline for real:

```
aws cloudwatch set-alarm-state --region us-east-1 \
  --alarm-name example-com-traffic-shutoff-bytes \
  --state-value ALARM --state-reason "Testing the shutoff"
```

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `domain_name` | Apex or primary hostname the site is served on, e.g. `example.com`. | `string` | n/a | yes |
| `domain_aliases` | Additional hostnames. `null` serves `www.<domain_name>`; `[]` serves only `domain_name`. | `list(string)` | `null` | no |
| `bucket_force_destroy` | Allow destroying the bucket while it still contains objects. | `bool` | `false` | no |
| `bucket_name` | S3 bucket for site content. Defaults to `domain_name`. | `string` | `null` | no |
| `bucket_versioning_enabled` | Keep previous versions of site objects. Disabling later suspends versioning. | `bool` | `false` | no |
| `certificate_arn` | Existing issued ACM certificate in us-east-1 covering every hostname. `null` creates one. | `string` | `null` | no |
| `certificate_key_algorithm` | Key algorithm for a module-created certificate: `RSA_2048`, `EC_prime256v1` or `EC_secp384r1`. | `string` | `"RSA_2048"` | no |
| `cloudfront_cache_policy_id` | Cache policy for the default behavior. | `string` | Managed-CachingOptimized | no |
| `cloudfront_comment` | Comment shown on the distribution. Defaults to `domain_name`. | `string` | `null` | no |
| `cloudfront_default_root_object` | Object returned for the site root. | `string` | `"index.html"` | no |
| `cloudfront_error_caching_min_ttl` | Seconds the error response is cached. | `number` | `10` | no |
| `cloudfront_error_page_path` | Page returned for missing objects. `null` uses CloudFront's default error. | `string` | `"/404.html"` | no |
| `cloudfront_error_response_code` | Status returned with the error page: `404`, or `200` for single-page apps. | `number` | `404` | no |
| `cloudfront_geo_restriction_locations` | ISO 3166-1 alpha-2 country codes for the geo restriction. | `list(string)` | `[]` | no |
| `cloudfront_geo_restriction_type` | `none`, `whitelist` or `blacklist`. | `string` | `"none"` | no |
| `cloudfront_http_version` | `http1.1`, `http2`, `http2and3` or `http3`. | `string` | `"http2and3"` | no |
| `cloudfront_ipv6_enabled` | Serve over IPv6 and create AAAA records. | `bool` | `true` | no |
| `cloudfront_minimum_protocol_version` | Minimum TLS policy for viewers. | `string` | `"TLSv1.2_2021"` | no |
| `cloudfront_price_class` | `PriceClass_100`, `PriceClass_200` or `PriceClass_All`. | `string` | `"PriceClass_100"` | no |
| `cloudfront_response_headers_policy_id` | Response headers policy for the default behavior. `null` adds none. | `string` | Managed-SecurityHeadersPolicy | no |
| `cloudfront_viewer_protocol_policy` | `redirect-to-https`, `https-only` or `allow-all`. | `string` | `"redirect-to-https"` | no |
| `cloudfront_web_acl_id` | WAFv2 web ACL ARN (scope `CLOUDFRONT`) to attach. | `string` | `null` | no |
| `route53_records_enabled` | Create A/AAAA alias records for every hostname. | `bool` | `true` | no |
| `route53_zone_id` | Public hosted zone ID. `null` looks it up by `route53_zone_name`. | `string` | `null` | no |
| `route53_zone_name` | Hosted zone to look up. Defaults to `domain_name`. | `string` | `null` | no |
| `tags` | Tags applied to every taggable resource. | `map(string)` | `{}` | no |
| `traffic_shutoff_bytes_threshold` | Bytes served in 5 minutes above which the site is shut off. | `number` | `5000000000` | no |
| `traffic_shutoff_email` | Address emailed on a shutoff. Required when the shutoff is enabled. | `string` | `null` | no |
| `traffic_shutoff_enabled` | Take the site offline when traffic passes either threshold. | `bool` | `false` | no |
| `traffic_shutoff_requests_threshold` | Requests in 5 minutes above which the site is shut off. | `number` | `250000` | no |

## Outputs

| Name | Description |
|------|-------------|
| `bucket_arn` | ARN of the site bucket. |
| `bucket_name` | Bucket to upload site content into. |
| `certificate_arn` | ACM certificate attached to the distribution. |
| `cloudfront_distribution_arn` | Distribution ARN, for scoping invalidation permissions. |
| `cloudfront_distribution_id` | Distribution ID, for cache invalidations after a deploy. |
| `cloudfront_domain_name` | `*.cloudfront.net` domain, for DNS outside Route 53. |
| `cloudfront_hosted_zone_id` | CloudFront's Route 53 zone ID, for alias records made elsewhere. |
| `site_hostnames` | Every hostname the distribution serves. |
| `site_url` | HTTPS URL of the site. |

## Resources created

| Resource | Notes |
|---|---|
| `aws_s3_bucket` | Private; all public access blocked. |
| `aws_s3_bucket_policy` | Allows `s3:GetObject` only from this distribution. |
| `aws_s3_bucket_public_access_block` | |
| `aws_s3_bucket_versioning` | `Suspended` unless `bucket_versioning_enabled`. |
| `aws_cloudfront_origin_access_control` | SigV4-signed requests from CloudFront to S3. |
| `aws_cloudfront_distribution` | |
| `aws_acm_certificate` + `aws_acm_certificate_validation` | Only when `certificate_arn` is `null`. |
| `aws_route53_record` | Certificate validation records, plus A/AAAA aliases when `route53_records_enabled`. |
| SNS topic and subscription, IAM role, Lambda function, log group, 2 CloudWatch alarms | Only when `traffic_shutoff_enabled`. The function can only read and update this distribution. |

## Notes

- **Missing pages return 404, not 403.** S3 returns 403 for a missing file because
  CloudFront can't list the bucket. The module returns `cloudfront_error_page_path` with
  `cloudfront_error_response_code` for both 403 and 404.
- **`index.html` only works at the site root.** Link to `about.html`, because `about/`
  won't load `about/index.html`.
- **Certificate renewal is automatic** as long as the validation records stay in
  the hosted zone.
- **Deploys need a cache invalidation.** CloudFront caches files for a day by
  default. Run `aws cloudfront create-invalidation --distribution-id <id> --paths "/*"`
  after uploading. The example workflow does this for you.
- **Security headers are on by default**, using the AWS managed SecurityHeadersPolicy.
  It sends HSTS, so returning visitors' browsers only use HTTPS for a year, and it stops
  other sites from framing yours. It does not set a Content-Security-Policy.
- **Destroy fails while the bucket has files in it**, unless `bucket_force_destroy = true`.

## License

[MIT](LICENSE)
