# Minimal sluice mirror bucket. See README.md for what this creates, what it
# leaves out, and docs/mirror-bucket-requirements.md for the contract it meets.

resource "aws_s3_bucket" "mirror" {
  bucket = var.bucket_name
}
