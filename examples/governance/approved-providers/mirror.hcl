# The mirror this repository governs. Edit the bucket, region, and platforms
# for your mirror; everything else in this directory is the approval list.

mirror {
  bucket    = "org-tf-mirror"
  region    = "us-east-1"
  platforms = ["linux_amd64", "linux_arm64", "darwin_arm64"]

  # registry.terraform.io serves a copy of HashiCorp's signing key that
  # expired 2026-04-18; HashiCorp's own export of the same fingerprint
  # (C874011F0AB405110D02105534365D9472D7468F) is valid to 2030. Refresh it
  # from https://www.hashicorp.com/.well-known/pgp-key.txt when it nears
  # expiry. Paths are relative to the repository root, where CI runs sluice.
  signing_key_files = ["keys/hashicorp.asc"]
}
