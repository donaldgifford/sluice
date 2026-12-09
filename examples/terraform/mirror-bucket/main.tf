# Minimal sluice mirror bucket. See README.md for what this creates, what it
# leaves out, and docs/mirror-bucket-requirements.md for the contract it meets.

resource "aws_s3_bucket" "mirror" {
  bucket = var.bucket_name
  tags   = var.tags
}

# Versioning is what makes sluice run in full mode: audit lines carry version
# IDs, and every delete only writes a recoverable delete marker.
resource "aws_s3_bucket_versioning" "mirror" {
  bucket = aws_s3_bucket.mirror.id

  versioning_configuration {
    status = "Enabled"
  }
}

# SSE-S3, never SSE-KMS: anonymous readers cannot decrypt KMS-encrypted
# objects, so KMS would break every provider install.
resource "aws_s3_bucket_server_side_encryption_configuration" "mirror" {
  bucket = aws_s3_bucket.mirror.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# All four settings stay on. A policy conditioned on aws:sourceVpce is
# evaluated as non-public, so the anonymous read below needs none relaxed.
resource "aws_s3_bucket_public_access_block" "mirror" {
  bucket = aws_s3_bucket.mirror.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ACLs off: the bucket owner owns every object, and only policy grants access.
resource "aws_s3_bucket_ownership_controls" "mirror" {
  bucket = aws_s3_bucket.mirror.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}
