# The bucket policy. Built with jsonencode from ARNs derived from
# var.bucket_name, so the rendered document is fully known at plan time and
# testable without AWS credentials.

locals {
  bucket_arn  = "arn:aws:s3:::${var.bucket_name}"
  objects_arn = "${local.bucket_arn}/*"
}
