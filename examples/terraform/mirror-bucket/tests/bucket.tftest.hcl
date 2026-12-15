# The non-policy posture and the mirror URL. The mocked provider cannot know
# the bucket's regional domain name, so the override supplies the shape S3
# returns; the test then checks what the example builds from it.

mock_provider "aws" {
  override_resource {
    target = aws_s3_bucket.mirror
    values = {
      bucket_regional_domain_name = "org-tf-mirror.s3.us-east-1.amazonaws.com"
    }
  }
}

variables {
  bucket_name      = "org-tf-mirror"
  vpc_endpoint_ids = ["vpce-0123456789abcdef0"]
}

run "mirror_url_is_the_regional_rest_endpoint" {
  # apply against the mock provider: no credentials, but computed attributes
  # resolve so the output is known.
  command = apply

  assert {
    condition     = can(regex("^https://org-tf-mirror\\.s3\\.[a-z0-9-]+\\.amazonaws\\.com/$", output.mirror_url))
    error_message = "mirror_url must be https://<bucket>.s3.<region>.amazonaws.com/ with a trailing slash."
  }
}

run "versioning_enabled" {
  command = plan

  assert {
    condition     = one(aws_s3_bucket_versioning.mirror.versioning_configuration).status == "Enabled"
    error_message = "Versioning must be Enabled: sluice needs it for full mode and recoverable deletes."
  }
}

run "sse_s3_encryption" {
  command = plan

  assert {
    condition     = one(one(aws_s3_bucket_server_side_encryption_configuration.mirror.rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256"
    error_message = "Default encryption must be SSE-S3 (AES256); anonymous readers cannot decrypt SSE-KMS."
  }
}

run "public_access_block_all_true" {
  command = plan

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.mirror.block_public_acls,
      aws_s3_bucket_public_access_block.mirror.block_public_policy,
      aws_s3_bucket_public_access_block.mirror.ignore_public_acls,
      aws_s3_bucket_public_access_block.mirror.restrict_public_buckets,
    ])
    error_message = "All four public access block settings must be true."
  }
}

run "acls_disabled" {
  command = plan

  assert {
    condition     = one(aws_s3_bucket_ownership_controls.mirror.rule).object_ownership == "BucketOwnerEnforced"
    error_message = "Object ownership must be BucketOwnerEnforced so ACLs never grant access."
  }
}
