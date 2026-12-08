variable "bucket_name" {
  description = "Name of the mirror bucket. Becomes part of the mirror URL."
  type        = string
}

variable "vpc_endpoint_ids" {
  description = "S3 VPC endpoint IDs anonymous provider installs may arrive through."
  type        = list(string)
}

variable "tags" {
  description = "Tags applied to the bucket."
  type        = map(string)
  default     = {}
}
