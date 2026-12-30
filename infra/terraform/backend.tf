terraform {
  backend "s3" {
    bucket              = "cpondoc-com-terraform-state-611277996849-us-east-2"
    key                 = "cpondoc.com/production/terraform.tfstate"
    region              = "us-east-2"
    encrypt             = true
    use_lockfile        = true
    allowed_account_ids = ["611277996849"]
  }
}
