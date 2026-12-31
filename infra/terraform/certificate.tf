provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"

  default_tags {
    tags = {
      Project   = "cpondoc.com"
      ManagedBy = "Terraform"
    }
  }
}

resource "aws_acm_certificate" "site" {
  provider                  = aws.us_east_1
  domain_name               = "cpondoc.com"
  subject_alternative_names = ["www.cpondoc.com"]
  validation_method         = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_acm_certificate" "backend_origin" {
  domain_name       = "api-origin.cpondoc.com"
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_acm_certificate_validation" "site" {
  provider                = aws.us_east_1
  certificate_arn         = aws_acm_certificate.site.arn
  validation_record_fqdns = [for option in aws_acm_certificate.site.domain_validation_options : option.resource_record_name]
}

resource "aws_acm_certificate_validation" "backend_origin" {
  certificate_arn         = aws_acm_certificate.backend_origin.arn
  validation_record_fqdns = [for option in aws_acm_certificate.backend_origin.domain_validation_options : option.resource_record_name]
}
