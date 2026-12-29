variable "aws_region" {
  description = "AWS region where the private static-site bucket will live."
  type        = string
}

variable "bucket_prefix" {
  description = "Prefix for the globally unique S3 bucket name."
  type        = string
  default     = "cpondoc-com"
}
