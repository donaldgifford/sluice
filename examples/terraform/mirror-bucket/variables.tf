variable "bucket_name" {
  description = "Name of the mirror bucket. Becomes part of the mirror URL."
  type        = string
}

variable "vpc_endpoint_ids" {
  description = "S3 VPC endpoint IDs anonymous provider installs may arrive through."
  type        = list(string)
}

variable "publisher_principal_arns" {
  description = <<-EOT
    IAM principal ARNs that run `sluice apply` and may call s3:DeleteObject
    (delete markers only). Empty denies s3:DeleteObject to everyone, and every
    `sluice apply` then fails at its capability probe, so set this to your
    publisher role.
  EOT
  type        = list(string)
  default     = []
}

variable "break_glass_principal_arns" {
  description = "IAM principal ARNs exempt from the s3:DeleteObjectVersion deny. Empty (the default) makes the deny absolute."
  type        = list(string)
  default     = []
}

variable "policy_admin_principal_arns" {
  description = <<-EOT
    IAM principal ARNs allowed to replace or delete the bucket policy. Include
    the identity that applies this configuration. Empty omits the
    DenyPolicyMutation statement.
  EOT
  type        = list(string)
  default     = []
}

variable "enable_policy_mutation_guard" {
  description = "Render the DenyPolicyMutation statement when policy_admin_principal_arns is set."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags applied to the bucket."
  type        = map(string)
  default     = {}
}
