# Static site infrastructure

This Terraform root creates a private S3 bucket for the Next.js static export in `out/`. CloudFront and deployment automation will be added separately.

## AWS credentials

Configure an AWS CLI profile locally, then select it in PowerShell:

```powershell
$env:AWS_PROFILE = "personal-site"
aws sts get-caller-identity
```

## Initialize and plan

```powershell
terraform -chdir=infra/terraform init
terraform -chdir=infra/terraform validate
terraform -chdir=infra/terraform plan -var="aws_region=us-east-1"
```

Review the plan before applying it. This first step creates the bucket only; it does not make the bucket public or serve the site.

Terraform state is local during this initial step and is ignored by Git. If Terraform later runs in GitHub Actions or is shared with another workstation, move the state to a remote backend. An S3 state backend needs its own bucket, separate from the site bucket.
