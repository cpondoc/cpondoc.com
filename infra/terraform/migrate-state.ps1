# Run once with AWS credentials available to Terraform. Pass the current
# CloudFront worktree's terraform.tfstate, never the older S3-only state.
# After migration, new checkouts only need terraform init.
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$SourceState,
    [string]$Terraform = 'terraform'
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Invoke-Terraform {
    param([string[]]$Arguments)
    & $Terraform @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Terraform failed. Preserve the migration directory and its state before retrying."
    }
}

$source = (Resolve-Path -LiteralPath $SourceState).Path
$state = Get-Content -LiteralPath $source -Raw | ConvertFrom-Json
$managed = @($state.resources | Where-Object { $_.mode -eq 'managed' })
if (-not ($managed | Where-Object { $_.type -eq 'aws_cloudfront_distribution' -and $_.name -eq 'site' })) {
    throw 'The source state must include the deployed CloudFront distribution.'
}
if ($state.outputs.site_bucket_name.value -ne 'cpondoc-com-611277996849-us-east-2') {
    throw 'The source state does not belong to the expected production site.'
}

$staging = Join-Path $PSScriptRoot '.state-migration'
if (Test-Path -LiteralPath $staging) {
    throw "Migration directory already exists: $staging. Resume Terraform there; do not overwrite its state with an older copy."
}
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'terraform.tfstate')) {
    throw 'Use a fresh worktree without local state for this migration.'
}

# Stage the configuration without the backend so Terraform can create its
# own storage first. The source state is preserved as a recovery copy.
New-Item -ItemType Directory -Path $staging | Out-Null
Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.tf' |
    Where-Object { $_.Name -ne 'backend.tf' } |
    Copy-Item -Destination $staging
Copy-Item -LiteralPath (Join-Path $PSScriptRoot '.terraform.lock.hcl') -Destination $staging
Copy-Item -LiteralPath $source -Destination (Join-Path $staging 'terraform.tfstate')

Invoke-Terraform -Arguments @("-chdir=$staging", 'init', '-input=false')
# Targeting is only for this one-time backend bootstrap. Terraform asks for
# approval before creating the bucket. All site resources remain in state.
$targets = @(
    'aws_s3_bucket.terraform_state',
    'aws_s3_bucket_versioning.terraform_state',
    'aws_s3_bucket_public_access_block.terraform_state',
    'aws_s3_bucket_ownership_controls.terraform_state',
    'aws_s3_bucket_server_side_encryption_configuration.terraform_state',
    'aws_s3_bucket_policy.terraform_state'
) | ForEach-Object { "-target=$_" }
Invoke-Terraform -Arguments (@("-chdir=$staging", 'apply', '-var=aws_region=us-east-2') + $targets)

Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'backend.tf') -Destination $staging
# Terraform asks before copying the complete state into S3.
Invoke-Terraform -Arguments @("-chdir=$staging", 'init', '-migrate-state')
Invoke-Terraform -Arguments @("-chdir=$PSScriptRoot", 'init', '-input=false')
Invoke-Terraform -Arguments @("-chdir=$PSScriptRoot", 'plan', '-var=aws_region=us-east-2')
