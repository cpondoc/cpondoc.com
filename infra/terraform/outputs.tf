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

output "backend_ecr_repository_url" {
  description = "URL of the private ECR repository for the Go backend image."
  value       = aws_ecr_repository.backend.repository_url
}

output "backend_load_balancer_url" {
  description = "Public HTTPS URL for the Go backend Application Load Balancer origin."
  value       = "https://api-origin.cpondoc.com"
}

output "backend_origin_dns_record" {
  description = "Create this CNAME in Namecheap so CloudFront can resolve the HTTPS ALB origin hostname."
  value = {
    type  = "CNAME"
    host  = "api-origin"
    value = aws_lb.backend.dns_name
    ttl   = "Automatic"
  }
}

output "backend_ecs_cluster_name" {
  description = "ECS cluster running the Go backend service."
  value       = aws_ecs_cluster.backend.name
}

output "backend_ecs_service_name" {
  description = "ECS service maintaining the Go backend task."
  value       = aws_ecs_service.backend.name
}

output "backend_api_task_definition_arn" {
  value = aws_ecs_task_definition.backend.arn
}

output "backend_database_bootstrap_task_definition_arn" {
  value = aws_ecs_task_definition.database_bootstrap.arn
}

output "backend_database_migrate_task_definition_arn" {
  value = aws_ecs_task_definition.database_migrate.arn
}

output "backend_task_subnet_ids" {
  value = aws_subnet.backend_public[*].id
}

output "backend_task_security_group_id" {
  value = aws_security_group.backend_tasks.id
}

output "blog_database_endpoint" {
  description = "Private PostgreSQL endpoint for the blog database."
  value       = aws_db_instance.blog.address
}

output "blog_database_port" {
  description = "Port for the blog PostgreSQL database."
  value       = aws_db_instance.blog.port
}

output "blog_database_name" {
  description = "Initial PostgreSQL database name for the blog."
  value       = aws_db_instance.blog.db_name
}

output "blog_database_master_secret_arn" {
  description = "Secrets Manager ARN for the RDS-managed master password. Do not use this account in the application."
  value       = aws_db_instance.blog.master_user_secret[0].secret_arn
}

output "cloudfront_distribution_id" {
  description = "ID of the site's CloudFront distribution."
  value       = aws_cloudfront_distribution.site.id
}

output "cloudfront_domain_name" {
  description = "Public HTTPS hostname for the static site."
  value       = aws_cloudfront_distribution.site.domain_name
}

output "cloudfront_certificate_arn" {
  description = "ACM certificate requested in us-east-1 for cpondoc.com and www.cpondoc.com."
  value       = aws_acm_certificate.site.arn
}

output "cloudfront_certificate_validation_records" {
  description = "Add these CNAME records at the DNS provider to validate the ACM certificate."
  value = [
    for option in aws_acm_certificate.site.domain_validation_options : {
      domain_name = option.domain_name
      name        = option.resource_record_name
      type        = option.resource_record_type
      value       = option.resource_record_value
    }
  ]
}

output "backend_origin_certificate_arn" {
  description = "ACM certificate requested in us-east-2 for api-origin.cpondoc.com."
  value       = aws_acm_certificate.backend_origin.arn
}

output "backend_origin_certificate_validation_records" {
  description = "Add these CNAME records at the DNS provider to validate the ALB origin certificate."
  value = [
    for option in aws_acm_certificate.backend_origin.domain_validation_options : {
      domain_name = option.domain_name
      name        = option.resource_record_name
      type        = option.resource_record_type
      value       = option.resource_record_value
    }
  ]
}
