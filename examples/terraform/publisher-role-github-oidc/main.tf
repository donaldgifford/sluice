# Optional GitHub OIDC role for `sluice apply`. The mirror-bucket example
# creates no IAM; use this if you want the publisher role created for you.

locals {
  oidc_host = "token.actions.githubusercontent.com"

  # Only workflows in one repository, running on one ref, may assume the role:
  # a pull request or another branch gets no publish credentials.
  trust_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "GitHubActionsOnRef"
        Effect    = "Allow"
        Principal = { Federated = var.oidc_provider_arn }
        Action    = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${local.oidc_host}:aud" = "sts.amazonaws.com"
            "${local.oidc_host}:sub" = "repo:${var.github_repository}:ref:${var.github_ref}"
          }
        }
      },
    ]
  })
}

resource "aws_iam_role" "publisher" {
  name               = var.role_name
  assume_role_policy = local.trust_policy
}

resource "aws_iam_role_policy" "publisher" {
  name   = "sluice-publish"
  role   = aws_iam_role.publisher.id
  policy = var.publisher_policy_json
}
