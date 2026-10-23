output "bucket_name" {
  description = "Set as the SITE_BUCKET repository variable for the deploy workflow."
  value       = module.static_site.bucket_name
}

output "cloudfront_distribution_id" {
  description = "Set as the CLOUDFRONT_DISTRIBUTION_ID repository variable for the deploy workflow."
  value       = module.static_site.cloudfront_distribution_id
}

output "site_url" {
  description = "HTTPS URL of the site."
  value       = module.static_site.site_url
}
