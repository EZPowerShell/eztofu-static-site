# -----------------------------------------------------------------------------
# Required
# -----------------------------------------------------------------------------

variable "domain_name" {
  description = "Apex or primary hostname the site is served on, e.g. example.com."
  type        = string

  validation {
    condition     = can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$", var.domain_name))
    error_message = "domain_name must be a lowercase hostname such as example.com, without a scheme or trailing dot."
  }
}

# -----------------------------------------------------------------------------
# Optional — domain
# -----------------------------------------------------------------------------

variable "domain_aliases" {
  description = "Additional hostnames served by the site. Null serves www.<domain_name>; an empty list serves only domain_name."
  type        = list(string)
  default     = null

  validation {
    condition = var.domain_aliases == null ? true : alltrue([
      for alias in var.domain_aliases :
      can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,63}$", alias))
    ])
    error_message = "Every domain_aliases entry must be a lowercase hostname such as www.example.com."
  }

  validation {
    condition     = var.domain_aliases == null ? true : !contains(var.domain_aliases, var.domain_name)
    error_message = "domain_aliases must not repeat domain_name."
  }
}

# -----------------------------------------------------------------------------
# Optional — S3 bucket
# -----------------------------------------------------------------------------

variable "bucket_force_destroy" {
  description = "Allow destroying the bucket while it still contains objects. Leave false outside of test environments."
  type        = bool
  default     = false
}

variable "bucket_name" {
  description = "Name of the S3 bucket holding the site content. Defaults to domain_name."
  type        = string
  default     = null

  validation {
    condition = var.bucket_name == null ? true : (
      can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.bucket_name)) &&
      !can(regex("\\.\\.", var.bucket_name))
    )
    error_message = "bucket_name must be 3-63 characters of lowercase letters, numbers, dots and hyphens, start and end with a letter or number, and not contain consecutive dots."
  }
}

variable "bucket_versioning_enabled" {
  description = "Keep previous versions of site objects. Once enabled, disabling suspends versioning rather than removing it."
  type        = bool
  default     = false
}

# -----------------------------------------------------------------------------
# Optional — ACM certificate
# -----------------------------------------------------------------------------

variable "certificate_arn" {
  description = "ARN of an existing, issued ACM certificate in us-east-1 covering every site hostname. Null creates and DNS-validates one."
  type        = string
  default     = null

  validation {
    condition     = var.certificate_arn == null ? true : can(regex("^arn:aws[a-z-]*:acm:us-east-1:[0-9]{12}:certificate/.+$", var.certificate_arn))
    error_message = "certificate_arn must be an ACM certificate ARN in us-east-1; CloudFront rejects certificates from any other region."
  }
}

variable "certificate_key_algorithm" {
  description = "Key algorithm for a module-created certificate. Ignored when certificate_arn is set."
  type        = string
  default     = "RSA_2048"

  validation {
    condition     = contains(["EC_prime256v1", "EC_secp384r1", "RSA_2048"], var.certificate_key_algorithm)
    error_message = "certificate_key_algorithm must be one CloudFront supports: EC_prime256v1, EC_secp384r1 or RSA_2048."
  }
}

# -----------------------------------------------------------------------------
# Optional — CloudFront
# -----------------------------------------------------------------------------

variable "cloudfront_cache_policy_id" {
  description = "Cache policy for the default behavior. Defaults to the AWS managed CachingOptimized policy."
  type        = string
  default     = "658327ea-f89d-4fab-a63d-7e88639e58f6"
}

variable "cloudfront_comment" {
  description = "Comment shown on the distribution in the AWS console. Defaults to domain_name."
  type        = string
  default     = null

  validation {
    condition     = var.cloudfront_comment == null ? true : length(var.cloudfront_comment) <= 128
    error_message = "cloudfront_comment must be 128 characters or fewer."
  }
}

variable "cloudfront_default_root_object" {
  description = "Object returned when a viewer requests the site root."
  type        = string
  default     = "index.html"

  validation {
    condition     = !startswith(var.cloudfront_default_root_object, "/")
    error_message = "cloudfront_default_root_object must not start with a slash, e.g. index.html."
  }
}

variable "cloudfront_error_caching_min_ttl" {
  description = "Seconds CloudFront caches the error page response before asking the origin again."
  type        = number
  default     = 10

  validation {
    condition     = var.cloudfront_error_caching_min_ttl >= 0
    error_message = "cloudfront_error_caching_min_ttl must be zero or greater."
  }
}

variable "cloudfront_error_page_path" {
  description = "Page returned for missing objects, with cloudfront_error_response_code as the status. Null returns CloudFront's default error instead."
  type        = string
  default     = "/404.html"

  validation {
    condition     = var.cloudfront_error_page_path == null ? true : startswith(var.cloudfront_error_page_path, "/")
    error_message = "cloudfront_error_page_path must start with a slash, e.g. /404.html."
  }
}

variable "cloudfront_error_response_code" {
  description = "Status code returned with the error page. Use 200 for single-page apps that route every path through index.html."
  type        = number
  default     = 404

  validation {
    condition     = contains([200, 404], var.cloudfront_error_response_code)
    error_message = "cloudfront_error_response_code must be 200 or 404."
  }
}

variable "cloudfront_geo_restriction_locations" {
  description = "ISO 3166-1 alpha-2 country codes the geo restriction applies to. Required unless the restriction type is none."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for code in var.cloudfront_geo_restriction_locations : can(regex("^[A-Z]{2}$", code))])
    error_message = "cloudfront_geo_restriction_locations must be two-letter uppercase country codes such as US."
  }

  validation {
    condition     = (var.cloudfront_geo_restriction_type == "none") == (length(var.cloudfront_geo_restriction_locations) == 0)
    error_message = "Set cloudfront_geo_restriction_locations when cloudfront_geo_restriction_type is whitelist or blacklist, and leave it empty when the type is none."
  }
}

variable "cloudfront_geo_restriction_type" {
  description = "Country restriction mode: none, whitelist (only listed countries) or blacklist (all but listed countries)."
  type        = string
  default     = "none"

  validation {
    condition     = contains(["blacklist", "none", "whitelist"], var.cloudfront_geo_restriction_type)
    error_message = "cloudfront_geo_restriction_type must be none, whitelist or blacklist."
  }
}

variable "cloudfront_http_version" {
  description = "Highest HTTP version viewers can use."
  type        = string
  default     = "http2and3"

  validation {
    condition     = contains(["http1.1", "http2", "http2and3", "http3"], var.cloudfront_http_version)
    error_message = "cloudfront_http_version must be http1.1, http2, http2and3 or http3."
  }
}

variable "cloudfront_ipv6_enabled" {
  description = "Serve the site over IPv6 and create AAAA records alongside A records."
  type        = bool
  default     = true
}

variable "cloudfront_minimum_protocol_version" {
  description = "Minimum TLS policy for viewer connections."
  type        = string
  default     = "TLSv1.2_2021"

  validation {
    condition     = can(regex("^TLSv1\\.[23]_[0-9]{4}$", var.cloudfront_minimum_protocol_version))
    error_message = "cloudfront_minimum_protocol_version must be a TLS 1.2 or 1.3 security policy such as TLSv1.2_2021."
  }
}

variable "cloudfront_price_class" {
  description = "Edge locations used: PriceClass_100 (North America and Europe), PriceClass_200 (adds most of Asia and Africa) or PriceClass_All."
  type        = string
  default     = "PriceClass_100"

  validation {
    condition     = contains(["PriceClass_100", "PriceClass_200", "PriceClass_All"], var.cloudfront_price_class)
    error_message = "cloudfront_price_class must be PriceClass_100, PriceClass_200 or PriceClass_All."
  }
}

variable "cloudfront_response_headers_policy_id" {
  description = "Response headers policy for the default behavior. Defaults to the AWS managed SecurityHeadersPolicy (HSTS, nosniff, X-Frame-Options, Referrer-Policy). Null adds none."
  type        = string
  default     = "67f7725c-6f97-4210-82d7-5512b31e9d03"
}

variable "cloudfront_viewer_protocol_policy" {
  description = "How viewers may connect: redirect-to-https, https-only or allow-all."
  type        = string
  default     = "redirect-to-https"

  validation {
    condition     = contains(["allow-all", "https-only", "redirect-to-https"], var.cloudfront_viewer_protocol_policy)
    error_message = "cloudfront_viewer_protocol_policy must be redirect-to-https, https-only or allow-all."
  }
}

variable "cloudfront_web_acl_id" {
  description = "ARN of a WAFv2 web ACL (scope CLOUDFRONT, in us-east-1) to attach. Null attaches none."
  type        = string
  default     = null

  validation {
    condition     = var.cloudfront_web_acl_id == null ? true : startswith(var.cloudfront_web_acl_id, "arn:")
    error_message = "cloudfront_web_acl_id must be a WAFv2 web ACL ARN."
  }
}

# -----------------------------------------------------------------------------
# Optional — Route 53
# -----------------------------------------------------------------------------

variable "route53_records_enabled" {
  description = "Create alias records pointing every site hostname at the distribution. Disable when DNS is managed elsewhere."
  type        = bool
  default     = true
}

variable "route53_zone_id" {
  description = "ID of the public hosted zone for the site. Null looks the zone up by route53_zone_name."
  type        = string
  default     = null

  validation {
    condition     = var.route53_zone_id == null ? true : can(regex("^Z[A-Z0-9]+$", var.route53_zone_id))
    error_message = "route53_zone_id must be a Route 53 hosted zone ID such as Z0123456789ABCDEFGHIJ."
  }
}

variable "route53_zone_name" {
  description = "Name of the public hosted zone to look up when route53_zone_id is null. Defaults to domain_name; set it when the site is a subdomain such as blog.example.com."
  type        = string
  default     = null
}

# -----------------------------------------------------------------------------
# Optional — tagging
# -----------------------------------------------------------------------------

variable "tags" {
  description = "Map of tags to apply to all taggable resources."
  type        = map(string)
  default     = {}
}

# -----------------------------------------------------------------------------
# Optional — traffic shutoff
# -----------------------------------------------------------------------------

variable "traffic_shutoff_bytes_threshold" {
  description = "Bytes served in 5 minutes above which the site is shut off. The default, 5 GB, is roughly 10,000 views of a 500 KB page."
  type        = number
  default     = 5000000000

  validation {
    condition     = var.traffic_shutoff_bytes_threshold > 0
    error_message = "traffic_shutoff_bytes_threshold must be greater than zero."
  }
}

variable "traffic_shutoff_email" {
  description = "Address emailed when the site is shut off. Required when traffic_shutoff_enabled is true; AWS sends a confirmation link that must be clicked."
  type        = string
  default     = null

  validation {
    condition     = var.traffic_shutoff_email == null ? true : can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.traffic_shutoff_email))
    error_message = "traffic_shutoff_email must be an email address."
  }
}

variable "traffic_shutoff_enabled" {
  description = "Take the site offline automatically when traffic passes either threshold, to cap the cost of a flood. It stays offline until re-enabled."
  type        = bool
  default     = false

  validation {
    condition     = !var.traffic_shutoff_enabled || var.traffic_shutoff_email != null
    error_message = "Set traffic_shutoff_email when traffic_shutoff_enabled is true, or the site could go offline without anyone knowing."
  }
}

variable "traffic_shutoff_requests_threshold" {
  description = "Requests in 5 minutes above which the site is shut off. Catches floods of small responses that stay under the bytes threshold."
  type        = number
  default     = 250000

  validation {
    condition     = var.traffic_shutoff_requests_threshold > 0
    error_message = "traffic_shutoff_requests_threshold must be greater than zero."
  }
}
