# Fixture for the plan-comment CI job: an empty LocalStack bucket against
# this manifest plans one add, so every PR shows the sticky comment.
mirror {
  bucket    = "sluice-plan-comment-ci"
  region    = "us-east-1"
  platforms = ["linux_amd64", "linux_arm64"]
}

provider "registry.terraform.io/hashicorp/null" {
  versions = ["3.2.4"]
}
