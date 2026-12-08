output "bucket_id" {
  description = "Name of the mirror bucket."
  value       = aws_s3_bucket.mirror.id
}
