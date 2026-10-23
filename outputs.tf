output "bucket_arn" {
  description = "ARN of the S3 bucket holding the site content; grant your deploy role s3:PutObject, s3:DeleteObject and s3:ListBucket on it."
  value       = aws_s3_bucket.this.arn
}

output "bucket_name" {
  description = "Name of the S3 bucket to upload site content into."
  value       = aws_s3_bucket.this.bucket
}

output "certificate_arn" {
  description = "ARN of the ACM certificate attached to the distribution, whether created by the module or passed in."
  value       = local.certificate_arn
}

output "cloudfront_distribution_arn" {
  description = "ARN of the CloudFront distribution; scope a deploy role's cloudfront:CreateInvalidation permission to it."
  value       = aws_cloudfront_distribution.this.arn
}

output "cloudfront_distribution_id" {
  description = "ID of the CloudFront distribution, used to invalidate its cache after a deploy."
  value       = aws_cloudfront_distribution.this.id
}

output "cloudfront_domain_name" {
  description = "CloudFront domain name (*.cloudfront.net); point DNS here when route53_records_enabled is false."
  value       = aws_cloudfront_distribution.this.domain_name
}

output "cloudfront_hosted_zone_id" {
  description = "Route 53 zone ID of CloudFront, for alias records created outside this module."
  value       = aws_cloudfront_distribution.this.hosted_zone_id
}

output "site_hostnames" {
  description = "Every hostname the distribution serves."
  value       = local.domain_hostnames
}

output "site_url" {
  description = "HTTPS URL of the site."
  value       = "https://${var.domain_name}"
}
