# Approved hashicorp/* providers. Merging a change here is the approval.

# The canary: never remove it. Every apply and every daily drift plan
# verifies one real provider end to end through it, so a broken pipeline
# shows up even on days nobody approves anything.
provider "registry.terraform.io/hashicorp/null" {
  versions = ["3.2.4"]
}
