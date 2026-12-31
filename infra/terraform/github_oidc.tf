locals {
  github_oidc_url             = "https://token.actions.githubusercontent.com"
  github_role_name            = "cpondoc-github-actions-deploy"
  github_subjects             = ["repo:cpondoc/cpondoc.com:ref:refs/heads/main"]
  backend_ecr_repository_name = "cpondoc-api"
  backend_ecr_repository_arn  = "arn:aws:ecr:${var.aws_region}:${data.aws_caller_identity.current.account_id}:repository/${local.backend_ecr_repository_name}"
}

resource "aws_iam_openid_connect_provider" "github_actions" {
  url            = local.github_oidc_url
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_policy_document" "github_actions_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github_actions.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.github_subjects
    }
  }
}

resource "aws_iam_role" "github_actions_deploy" {
  name                 = local.github_role_name
  assume_role_policy   = data.aws_iam_policy_document.github_actions_assume_role.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "github_actions_deploy" {
  statement {
    sid       = "ManageSiteAndTerraformStateObjects"
    effect    = "Allow"
    actions   = ["s3:ListBucket", "s3:GetBucketLocation", "s3:Get*", "s3:GetBucketVersioning", "s3:PutBucketPolicy", "s3:GetBucketPolicy", "s3:PutBucketPublicAccessBlock", "s3:GetBucketPublicAccessBlock", "s3:PutEncryptionConfiguration", "s3:GetEncryptionConfiguration", "s3:PutBucketOwnershipControls", "s3:GetBucketOwnershipControls", "s3:PutBucketVersioning"]
    resources = ["arn:aws:s3:::cpondoc-com-611277996849-us-east-2", "arn:aws:s3:::cpondoc-com-terraform-state-611277996849-us-east-2"]
  }

  statement {
    sid       = "ManageSiteAndTerraformStateContents"
    effect    = "Allow"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["arn:aws:s3:::cpondoc-com-611277996849-us-east-2/*", "arn:aws:s3:::cpondoc-com-terraform-state-611277996849-us-east-2/cpondoc.com/production/terraform.tfstate", "arn:aws:s3:::cpondoc-com-terraform-state-611277996849-us-east-2/cpondoc.com/production/terraform.tfstate.tflock"]
  }

  statement {
    sid       = "ManageCloudFrontAndInvalidateCache"
    effect    = "Allow"
    actions   = ["cloudfront:*"]
    resources = ["*"]
  }

  statement {
    sid    = "ReadAndMaintainThisGitHubRole"
    effect = "Allow"
    actions = [
      "iam:GetOpenIDConnectProvider",
      "iam:GetRole",
      "iam:GetRolePolicy",
      "iam:ListAttachedRolePolicies",
      "iam:ListRolePolicies",
      "iam:UpdateAssumeRolePolicy",
      "iam:PutRolePolicy",
      "iam:DeleteRolePolicy",
    ]
    resources = [
      "arn:aws:iam::611277996849:oidc-provider/token.actions.githubusercontent.com",
      "arn:aws:iam::611277996849:role/${local.github_role_name}",
    ]
  }

  statement {
    sid    = "ManageCloudFrontCertificate"
    effect = "Allow"
    actions = [
      "acm:RequestCertificate",
      "acm:DescribeCertificate",
      "acm:DeleteCertificate",
      "acm:AddTagsToCertificate",
      "acm:ListTagsForCertificate",
      "acm:RemoveTagsFromCertificate",
    ]
    resources = ["*"]
  }

  statement {
    sid       = "ReadCallerIdentity"
    effect    = "Allow"
    actions   = ["sts:GetCallerIdentity"]
    resources = ["*"]
  }

  statement {
    sid       = "ManageBackendECRRepository"
    effect    = "Allow"
    actions   = ["ecr:*"]
    resources = [local.backend_ecr_repository_arn]
  }

  statement {
    sid       = "AuthenticateToECR"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "github_actions_deploy" {
  name   = "cpondoc-github-actions-deploy"
  role   = aws_iam_role.github_actions_deploy.id
  policy = data.aws_iam_policy_document.github_actions_deploy.json
}

output "github_actions_role_arn" {
  description = "Set this as the GitHub repository variable AWS_ROLE_TO_ASSUME."
  value       = aws_iam_role.github_actions_deploy.arn
}




