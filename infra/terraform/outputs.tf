output "site_bucket_name" {
  description = "Private S3 bucket for the exported site files."
  value       = aws_s3_bucket.site.bucket
}

output "site_bucket_arn" {
  description = "ARN of the private static-site bucket."
  value       = aws_s3_bucket.site.arn
}

output "aws_region" {
  description = "Region containing the site bucket."
  value       = var.aws_region
}

output "cloudfront_distribution_id" {
  description = "ID of the site's CloudFront distribution."
  value       = aws_cloudfront_distribution.site.id
}

output "cloudfront_domain_name" {
  description = "Public HTTPS hostname for the static site."
  value       = aws_cloudfront_distribution.site.domain_name
}
