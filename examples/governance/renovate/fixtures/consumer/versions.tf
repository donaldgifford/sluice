# Fixture consumer for the outflow config. Upstream has newer versions;
# the mirror fixture serves only 3.2.2 and 3.2.3, so the only proposal
# is 3.2.3.
terraform {
  required_providers {
    null = {
      source  = "hashicorp/null"
      version = "3.2.2"
    }
  }
}
