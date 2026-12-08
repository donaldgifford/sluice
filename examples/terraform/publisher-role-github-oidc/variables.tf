variable "role_name" {
  description = "Name of the publisher role."
  type        = string
  default     = "sluice-publisher"
}

variable "oidc_provider_arn" {
  description = "ARN of the account's existing GitHub Actions OIDC provider (token.actions.githubusercontent.com)."
  type        = string

  validation {
    condition     = can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:oidc-provider/token\\.actions\\.githubusercontent\\.com$", var.oidc_provider_arn))
    error_message = "oidc_provider_arn must be the GitHub Actions OIDC provider ARN."
  }
}

variable "github_repository" {
  description = "The one repository allowed to assume the role, as owner/name (the approved-versions repo)."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "github_repository must be owner/name."
  }
}

variable "github_ref" {
  description = "The one Git ref allowed to assume the role. Publishing happens on merge to main."
  type        = string
  default     = "refs/heads/main"
}

variable "publisher_policy_json" {
  description = "Identity policy to attach: the mirror-bucket example's publisher_policy_json output."
  type        = string
}
