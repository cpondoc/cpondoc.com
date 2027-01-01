variable "aws_region" {
  description = "AWS region where the private static-site bucket will live."
  type        = string
}

variable "bucket_prefix" {
  description = "Prefix for the globally unique S3 bucket name."
  type        = string
  default     = "cpondoc-com"
}

variable "backend_image_tag" {
  description = "ECR tag to run for the backend service."
  type        = string
  default     = "sha-dfad75d0bf39fd70e1aba22062b1d21b2f399981"
}

variable "database_instance_class" {
  description = "RDS instance class for the blog PostgreSQL database."
  type        = string
  default     = "db.t4g.micro"
}
