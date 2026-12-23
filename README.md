# eztofu-static-site

Host a static website on AWS with one module block. Give it a domain name and it
creates a private S3 bucket, a CloudFront distribution that reads from that bucket
through Origin Access Control, a DNS-validated ACM certificate, and the Route 53
records that point your domain at CloudFront. Every other setting has a sensible
default and can be overridden.

Works with OpenTofu and Terraform.

```
viewer ──HTTPS──▶ CloudFront ──OAC (SigV4)──▶ private S3 bucket
                     ▲
     Route 53 A/AAAA │ alias        ACM certificate (us-east-1, DNS-validated)
```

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

That serves `https://example.com` and `https://www.example.com`. Upload your site
to the `bucket_name` output, for example with `aws s3 sync ./site s3://<bucket_name>/ --delete`.

The `providers` block is required even if your default provider is already in
us-east-1; in that case pass `aws.us_east_1 = aws`.

A complete example, including a starter site and a GitHub Actions workflow that
publishes it, is in [`examples/basic`](examples/basic).

## Prerequisites

1. **OpenTofu or Terraform 1.10 or later**, with the AWS provider `~> 5.0`
   and the archive provider `~> 2.4` (installed by `init`).
2. **A public Route 53 hosted zone for the domain**, already delegated from your
   registrar (the registrar's name servers must be the zone's four `NS` values).
   The module looks the zone up by name, or uses `route53_zone_id` if you pass it.
   ACM validates the certificate through this zone, so the first apply waits
   (up to 75 minutes) until delegation works. Not needed if you pass
   `certificate_arn` and set `route53_records_enabled = false`.
3. **A globally unique bucket name.** The bucket defaults to the domain name;
   if someone else already owns a bucket with that name, set `bucket_name`.
4. **Two AWS provider configurations**: your default one (any region; the bucket
   is created there) and one aliased `us_east_1`, passed in through `providers`.
5. **IAM permissions for whoever runs `tofu apply`**:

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

6. **For automated deploys only**: an IAM role your CI can assume, allowed
   `s3:PutObject`, `s3:DeleteObject` and `s3:ListBucket` on the bucket and
   `cloudfront:CreateInvalidation` on the distribution. See
   [`examples/basic`](examples/basic) for a GitHub Actions setup.

## Configuration

Only `domain_name` is required. Everything else is optional.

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

  # Take the site offline and email you if traffic floods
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
| Lower cost, North America and Europe only | default (`PriceClass_100`) |
| Faster for visitors worldwide | `cloudfront_price_class = "PriceClass_All"` |
| Cap the cost of a traffic flood | `traffic_shutoff_enabled = true`, `traffic_shutoff_email = "you@example.com"` ([details](#traffic-shutoff)) |
| Get an email when CloudFront starts costing money | Call [`modules/cloudfront-budget`](modules/cloudfront-budget) once per account |
| No security headers | `cloudfront_response_headers_policy_id = null` |

### Traffic shutoff

CloudFront bills for traffic with no spending cap. With `traffic_shutoff_enabled = true`,
two CloudWatch alarms watch the distribution, and if either passes its threshold in a
5-minute window a Lambda function disables the distribution and you get an email.

- **Confirm the subscription.** AWS emails a confirmation link after the first apply;
  until you click it, no alerts reach you. The shutoff itself works either way.
- **It is not instant.** Allow roughly 5-15 minutes for metrics, the alarm and
  CloudFront's own rollout. Traffic served in that time is still billed.
- **The site stays offline until you bring it back**, from the CloudFront console or with
  a new apply. Any apply re-enables it, so pause automated applies during an attack.
- **Anyone able to send enough traffic can take the site offline.** Use a WAF rate limit
  or a CloudFront flat-rate plan instead for sites that must stay up.
- **It does not catch slow floods** that stay under the thresholds. Add the
  [`cloudfront-budget`](modules/cloudfront-budget) module once per account as a backstop.
- **Cost:** two CloudWatch alarms per site. The Lambda function and emails are
  effectively free at this volume.

Test it once, which really does take the site offline:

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

Inputs are validated at plan time: hostnames, bucket names, ARNs, enum values,
and combinations such as a geo restriction type without countries all fail
before anything is created.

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

- **Missing pages return 404, not 403.** The bucket policy grants CloudFront
  `s3:GetObject` only, so S3 answers 403 for a missing key; the module maps both
  403 and 404 to `cloudfront_error_page_path` with `cloudfront_error_response_code`.
- **Subdirectory index pages are not rewritten.** `default_root_object` only
  applies to `/`. Link to `about.html` rather than `about/`, or attach a
  CloudFront Function yourself if you need directory indexes.
- **Certificate renewal is automatic** as long as the validation records stay in
  the hosted zone.
- **Deploys need a cache invalidation.** The default cache policy caches objects
  for up to a day; run `aws cloudfront create-invalidation --paths "/*"` after
  uploading (the example workflow does this).
- **Security headers are on by default**, using the AWS managed SecurityHeadersPolicy.
  It sends HSTS, so browsers that have visited will insist on HTTPS for a year, and it
  blocks other sites from framing yours. It does not set a Content-Security-Policy.
- **Destroying** fails while the bucket has objects unless `bucket_force_destroy = true`.
