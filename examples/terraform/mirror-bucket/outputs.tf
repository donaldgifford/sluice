output "bucket_id" {
  description = "Name of the mirror bucket."
  value       = aws_s3_bucket.mirror.id
}

output "bucket_arn" {
  description = "ARN of the mirror bucket."
  value       = aws_s3_bucket.mirror.arn
}

output "mirror_url" {
  description = "Network mirror URL for provider_installation, with the trailing slash Terraform needs."
  value       = "https://${aws_s3_bucket.mirror.bucket_regional_domain_name}/"
}

output "bucket_policy_json" {
  description = "The rendered bucket policy."
  value       = local.bucket_policy
}

# Identity policies for the roles that run sluice. This configuration creates
# no IAM; attach these to roles you own (see README.md and
# ../publisher-role-github-oidc for a ready-made GitHub OIDC role).

output "publisher_policy_json" {
  description = "Least-privilege identity policy for the `sluice apply` role."
  value = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListMirror"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = local.bucket_arn
      },
      {
        Sid      = "PublishMirror"
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = local.objects_arn
      },
    ]
  })
}

output "planner_policy_json" {
  description = "Read-only identity policy for `sluice plan` and the drift backstop (run plan without --verbose)."
  value = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListMirror"
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = local.bucket_arn
      },
      {
        Sid      = "ReadMirror"
        Effect   = "Allow"
        Action   = "s3:GetObject"
        Resource = local.objects_arn
      },
    ]
  })
}
