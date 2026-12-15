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
    local.deny_object_version_deletion,
    local.deny_object_deletion,
    local.deny_policy_mutation,
  ] : s if s != null]

  # Keeps the statements above from being quietly removed: only the listed
  # admins may replace or delete this policy. Unlike the delete denies, an
  # empty admin list renders nothing rather than an unconditional deny, which
  # would lock out the Terraform that manages this bucket.
  deny_policy_mutation = var.enable_policy_mutation_guard && length(var.policy_admin_principal_arns) > 0 ? {
    Sid       = "DenyPolicyMutation"
    Effect    = "Deny"
    Principal = "*"
    Action    = ["s3:PutBucketPolicy", "s3:DeleteBucketPolicy"]
    Resource  = local.bucket_arn
    Condition = {
      ArnNotLike = { "aws:PrincipalArn" = var.policy_admin_principal_arns }
    }
  } : null

  # Delete protection, split by what each action can do (IMPL-0003 Open
  # Question 1). Both statements follow one rendering rule: an empty exception
  # list renders an unconditional deny, because an empty ArnNotLike condition is
  # invalid IAM.

  # s3:DeleteObjectVersion is the only action that destroys bytes. Nobody
  # outside the break-glass list may use it; the default empty list makes the
  # deny absolute.
  deny_object_version_deletion = merge({
    Sid       = "DenyObjectVersionDeletion"
    Effect    = "Deny"
    Principal = "*"
    Action    = "s3:DeleteObjectVersion"
    Resource  = local.objects_arn
    }, length(var.break_glass_principal_arns) == 0 ? {} : {
    Condition = {
      ArnNotLike = { "aws:PrincipalArn" = var.break_glass_principal_arns }
    }
  })

  # s3:DeleteObject only writes a delete marker on this versioned bucket. The
  # publisher needs it to move yanked versions to _quarantine/ and to remove
  # its probe scratch key; everyone else is denied.
  deny_object_deletion = merge({
    Sid       = "DenyObjectDeletion"
    Effect    = "Deny"
    Principal = "*"
    Action    = "s3:DeleteObject"
    Resource  = local.objects_arn
    }, length(var.publisher_principal_arns) == 0 ? {} : {
    Condition = {
      ArnNotLike = { "aws:PrincipalArn" = var.publisher_principal_arns }
    }
  })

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
