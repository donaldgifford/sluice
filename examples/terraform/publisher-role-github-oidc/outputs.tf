output "role_arn" {
  description = "Publisher role ARN: pass it to the mirror-bucket example's publisher_principal_arns and to aws-actions/configure-aws-credentials."
  value       = aws_iam_role.publisher.arn
}

output "trust_policy_json" {
  description = "The rendered trust policy."
  value       = local.trust_policy
}
