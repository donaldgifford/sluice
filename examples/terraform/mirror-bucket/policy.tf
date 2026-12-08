# The bucket policy. Built with jsonencode from ARNs derived from
# var.bucket_name, so the rendered document is fully known at plan time and
# testable without AWS credentials.

locals {
  bucket_arn  = "arn:aws:s3:::${var.bucket_name}"
  objects_arn = "${local.bucket_arn}/*"

  # Statements in render order. A conditional statement is null when switched
  # off, and nulls are dropped here.
  policy_statements = [for s in [
    local.allow_mirror_read_from_vpce,
    local.deny_anonymous_reserved_read,
    local.deny_insecure_transport,
  ] : s if s != null]

  deny_insecure_transport = {
    Sid       = "DenyInsecureTransport"
    Effect    = "Deny"
    Principal = "*"
    Action    = "s3:*"
    Resource  = [local.bucket_arn, local.objects_arn]
    Condition = {
      Bool = { "aws:SecureTransport" = "false" }
    }
  }

  # sluice reserves every key starting with "_" (_quarantine/, _sluice/,
  # _meta/); no registry hostname can start with one. Anonymous requests carry
  # no principal ARN, so this deny reaches them and only them: the publisher
  # and planner still read quarantine copies and records.
  deny_anonymous_reserved_read = {
    Sid       = "DenyAnonymousReservedRead"
    Effect    = "Deny"
    Principal = "*"
    Action    = "s3:GetObject"
    Resource  = "${local.bucket_arn}/_*"
    Condition = {
      Null = { "aws:PrincipalArn" = "true" }
    }
  }

  # Terraform's network mirror client sends unauthenticated GETs, so the read
  # is anonymous. Conditioning it on the VPC endpoint keeps it non-public.
  allow_mirror_read_from_vpce = {
    Sid       = "AllowMirrorReadFromVPCE"
    Effect    = "Allow"
    Principal = "*"
    Action    = "s3:GetObject"
    Resource  = local.objects_arn
    Condition = {
      StringEquals = { "aws:sourceVpce" = var.vpc_endpoint_ids }
    }
  }

  bucket_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = local.policy_statements
  })
}

resource "aws_s3_bucket_policy" "mirror" {
  bucket = aws_s3_bucket.mirror.id
  policy = local.bucket_policy

  # The public access block must exist first, or S3 may evaluate this policy
  # against a bucket that still allows public policies.
  depends_on = [aws_s3_bucket_public_access_block.mirror]
}
