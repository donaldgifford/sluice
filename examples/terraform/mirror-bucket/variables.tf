variable "bucket_name" {
  description = "Name of the mirror bucket. Becomes part of the mirror URL."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.bucket_name))
    error_message = "bucket_name must be a valid S3 bucket name: 3-63 lowercase letters, digits, dots, and hyphens, starting and ending with a letter or digit."
  }
}

variable "vpc_endpoint_ids" {
  description = "S3 VPC endpoint IDs anonymous provider installs may arrive through. At least one is required: the read grant is never public."
  type        = list(string)

  validation {
    condition     = length(var.vpc_endpoint_ids) > 0
    error_message = "vpc_endpoint_ids must name at least one VPC endpoint."
  }

  validation {
    condition     = alltrue([for id in var.vpc_endpoint_ids : can(regex("^vpce-[0-9a-f]+$", id))])
    error_message = "Every vpc_endpoint_ids entry must be a VPC endpoint ID (vpce-...)."
  }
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

  validation {
    condition     = alltrue([for arn in var.publisher_principal_arns : can(regex("^arn:aws[a-z-]*:(iam|sts)::", arn))])
    error_message = "Every publisher_principal_arns entry must be an IAM or STS principal ARN."
  }
}

variable "break_glass_principal_arns" {
  description = "IAM principal ARNs exempt from the s3:DeleteObjectVersion deny. Empty (the default) makes the deny absolute."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for arn in var.break_glass_principal_arns : can(regex("^arn:aws[a-z-]*:(iam|sts)::", arn))])
    error_message = "Every break_glass_principal_arns entry must be an IAM or STS principal ARN."
  }
}

variable "policy_admin_principal_arns" {
  description = <<-EOT
    IAM principal ARNs allowed to replace or delete the bucket policy. Include
    the identity that applies this configuration. Empty omits the
    DenyPolicyMutation statement.
  EOT
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for arn in var.policy_admin_principal_arns : can(regex("^arn:aws[a-z-]*:(iam|sts)::", arn))])
    error_message = "Every policy_admin_principal_arns entry must be an IAM or STS principal ARN."
  }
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
