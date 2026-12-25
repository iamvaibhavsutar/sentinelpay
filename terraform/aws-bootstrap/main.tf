# PERSISTENT, near-zero cost resources. Apply once; keep until the project ends.
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

provider "aws" {
  region = var.region
  default_tags { tags = { Project = "sentinelpay" } }
}

variable "region" { default = "ap-south-1" }
variable "email" { type = string }
variable "github_owner" { default = "iamvaibhavsutar" }
variable "github_repo" { default = "sentinelpay" }
variable "github_owner_id" { type = number }
variable "github_repo_id" { type = number }
variable "create_github_oidc_provider" { default = true } # false if it already exists

data "aws_caller_identity" "me" {}

resource "aws_ecr_repository" "svc" {
  for_each             = toset(["payment-api", "fraud-api"])
  name                 = "sentinelpay/${each.key}"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true
  image_scanning_configuration { scan_on_push = true }
}

resource "aws_ecr_lifecycle_policy" "svc" {
  for_each   = aws_ecr_repository.svc
  repository = each.value.name
  policy = jsonencode({ rules = [{ rulePriority = 1, description = "keep 5 images",
    selection = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 5 },
  action = { type = "expire" } }] })
}

# Model registry + DB backups
resource "aws_s3_bucket" "data" {
  bucket        = "sentinelpay-${data.aws_caller_identity.me.account_id}-${var.region}"
  force_destroy = true
}
resource "aws_s3_bucket_versioning" "data" {
  bucket = aws_s3_bucket.data.id
  versioning_configuration { status = "Enabled" }
}
resource "aws_s3_bucket_public_access_block" "data" {
  bucket                  = aws_s3_bucket.data.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_budgets_budget" "monthly" {
  name         = "sentinelpay-monthly"
  budget_type  = "COST"
  limit_amount = "30"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"
  cost_types { include_credit = false } # otherwise credits hide the spend
  dynamic "notification" {
    for_each = [50, 80, 100]
    content {
      comparison_operator        = "GREATER_THAN"
      threshold                  = notification.value
      threshold_type             = "PERCENTAGE"
      notification_type          = "ACTUAL"
      subscriber_email_addresses = [var.email]
    }
  }
}

# GitHub Actions logs in with a short-lived token: no access keys stored anywhere
resource "aws_iam_openid_connect_provider" "github" {
  count          = var.create_github_oidc_provider ? 1 : 0
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

locals {
  oidc_arn = "arn:aws:iam::${data.aws_caller_identity.me.account_id}:oidc-provider/token.actions.githubusercontent.com"
  # Repos created after 15 July 2026 use the "immutable" subject with numeric IDs
  subject = "repo:${var.github_owner}@${var.github_owner_id}/${var.github_repo}@${var.github_repo_id}:ref:refs/heads/main"
}

resource "aws_iam_role" "ci" {
  name = "sentinelpay-github-ci"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Federated = local.oidc_arn },
      Action = "sts:AssumeRoleWithWebIdentity",
      Condition = { StringEquals = {
        "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
    "token.actions.githubusercontent.com:sub" = local.subject } } }]
  })
  depends_on = [aws_iam_openid_connect_provider.github]
}

resource "aws_iam_role_policy" "ci" {
  role = aws_iam_role.ci.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = "ecr:GetAuthorizationToken", Resource = "*" },
      { Effect = "Allow", Action = ["ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload",
        "ecr:UploadLayerPart", "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer"], Resource = [for r in aws_ecr_repository.svc : r.arn] },
      { Effect = "Allow", Action = "s3:PutObject", Resource = "${aws_s3_bucket.data.arn}/models/*" }
    ]
  })
}

output "bucket" { value = aws_s3_bucket.data.bucket }
output "ci_role_arn" { value = aws_iam_role.ci.arn }
output "registry" { value = "${data.aws_caller_identity.me.account_id}.dkr.ecr.${var.region}.amazonaws.com" }
