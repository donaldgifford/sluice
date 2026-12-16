# Fixture manifest for the inflow config: a single-line list, a
# multi-line list, and a non-default registry.
provider "registry.terraform.io/hashicorp/null" {
  versions = ["3.2.3"]
}

provider "registry.terraform.io/hashicorp/random" {
  versions = [
    "3.6.0",
    "3.6.2",
  ]
}

provider "registry.opentofu.org/hashicorp/time" {
  versions = ["0.11.1"]
}
