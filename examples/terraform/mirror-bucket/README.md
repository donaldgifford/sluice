# Mirror bucket example

A bare-minimum AWS S3 bucket that `sluice` can publish to and Terraform or
OpenTofu can install providers from. Copy it into your own repository and adapt
it; it is a starting point, not a versioned module. It uses only `hashicorp/aws`
resources.

The contract this bucket meets is written down in
[`docs/mirror-bucket-requirements.md`](../../../docs/mirror-bucket-requirements.md).
Any bucket that meets the same contract works with `sluice`.

## What it creates

- An S3 bucket with versioning enabled, SSE-S3 encryption, all four Block Public
  Access settings on, and bucket-owner-enforced object ownership (no ACLs).
- A bucket policy with these statements, each with a stable `Sid`:

| Sid                         | Effect                                                                                     |
| --------------------------- | ------------------------------------------------------------------------------------------ |
| `AllowMirrorReadFromVPCE`   | Anonymous `s3:GetObject`, only through `vpc_endpoint_ids`                                  |
| `DenyAnonymousReservedRead` | Anonymous reads of `_`-prefixed keys (`_quarantine/`, `_sluice/`, `_meta/`) are denied     |
| `DenyInsecureTransport`     | Every non-TLS request is denied                                                            |
| `DenyObjectVersionDeletion` | `s3:DeleteObjectVersion` denied outside `break_glass_principal_arns` (absolute by default) |
| `DenyObjectDeletion`        | `s3:DeleteObject` denied outside `publisher_principal_arns`                                |
| `DenyPolicyMutation`        | Policy replace/delete denied outside `policy_admin_principal_arns` (only when that is set) |

- Outputs: `bucket_id`, `bucket_arn`, `mirror_url`, `bucket_policy_json`, and
  two identity policies for the roles that run `sluice`: `publisher_policy_json`
  and `planner_policy_json`.

## What it deliberately does not create

- **IAM roles.** Attach `publisher_policy_json` to the role that runs
  `sluice apply` and `planner_policy_json` to the one that runs `sluice plan`.
  [`../publisher-role-github-oidc`](../publisher-role-github-oidc) is a separate
  small example that creates a GitHub OIDC publisher role for you.
- **The VPC endpoint.** Pass the ID of an existing S3 gateway or interface
  endpoint.
- **CloudTrail data events, access logging, Object Lock, lifecycle rules.** See
  [Extending it](#extending-it).

## Delete protection, and why the publisher may delete

`sluice` never destroys anything, but it does call `s3:DeleteObject`: a yank
copies the version's document, zips, and signatures to `_quarantine/`, then
removes the originals, and every `apply` deletes its capability-probe scratch
key. On this versioned bucket those deletes only write delete markers.
`s3:DeleteObjectVersion`, the one action that destroys bytes, is denied to
everyone outside the break-glass list.

**Set `publisher_principal_arns`.** With it empty, `s3:DeleteObject` is denied
to everyone and every `sluice apply` fails at its probe.

**Set `policy_admin_principal_arns` to the identity that applies this
configuration.** An empty list omits `DenyPolicyMutation` rather than rendering
a deny that would lock that identity out.

## Usage

```hcl
module "provider_mirror" {
  source = "./modules/mirror-bucket" # wherever you copied this directory

  bucket_name      = "org-tf-mirror"
  vpc_endpoint_ids = ["vpce-0123456789abcdef0"]

  publisher_principal_arns    = ["arn:aws:iam::111122223333:role/sluice-publisher"]
  policy_admin_principal_arns = ["arn:aws:iam::111122223333:role/terraform-admin"]
}

output "mirror_url" {
  value = module.provider_mirror.mirror_url
}
```

`mirror_url` is `https://<bucket>.s3.<region>.amazonaws.com/`. Point Terraform
or OpenTofu at it from their CLI configuration (`.terraformrc`, or the file
named by `TF_CLI_CONFIG_FILE`):

```hcl
provider_installation {
  network_mirror {
    url = "https://org-tf-mirror.s3.us-east-1.amazonaws.com/"
  }
}
```

With no `direct {}` block the mirror is the only provider source, so an
unapproved provider fails to install. The installing host must reach S3 through
one of `vpc_endpoint_ids`.

Name the same bucket and region in the `sluice` manifest:

```hcl
mirror {
  bucket    = "org-tf-mirror"
  region    = "us-east-1"
  platforms = ["linux_amd64", "darwin_arm64"]
}
```

## Extending it

Each of these is a resource or two added next to `main.tf`.

**Object Lock** (creation time only; it cannot be added to an existing bucket):
set `object_lock_enabled = true` on `aws_s3_bucket.mirror` and add an
`aws_s3_bucket_object_lock_configuration` with a `GOVERNANCE` or `COMPLIANCE`
default retention.

**Noncurrent-version transition** (cost control that keeps every byte; never add
expiration):

```hcl
resource "aws_s3_bucket_lifecycle_configuration" "mirror" {
  bucket = aws_s3_bucket.mirror.id

  rule {
    id     = "noncurrent-to-ia"
    status = "Enabled"
    filter {}

    noncurrent_version_transition {
      noncurrent_days = 90
      storage_class   = "STANDARD_IA"
    }
  }
}
```

**Access logging** (the read-side forensics record):

```hcl
resource "aws_s3_bucket_logging" "mirror" {
  bucket        = aws_s3_bucket.mirror.id
  target_bucket = "org-access-logs"
  target_prefix = "tf-mirror/"
}
```

**Cross-account publisher:** in another account the role's identity policy is
not enough; add an `Allow` for the role ARN to `local.policy_statements` with
the same actions as `publisher_policy_json`, and list the role in
`publisher_principal_arns`.

## Testing

`tests/` holds `terraform test` suites that run against a mocked AWS provider:
no credentials, no network.

| Suite                     | Covers                                                                |
| ------------------------- | --------------------------------------------------------------------- |
| `policy.tftest.hcl`       | Every default statement, compared whole after decoding the policy     |
| `conditionals.tftest.hcl` | Exception lists empty vs populated; `DenyPolicyMutation` on and off   |
| `validation.tftest.hcl`   | Each variable validation rejects bad input                            |
| `bucket.tftest.hcl`       | `mirror_url` shape, versioning, SSE-S3, public access block, ACLs off |

They pass under Terraform ≥ 1.7 and OpenTofu ≥ 1.8. From this directory:

```sh
terraform init -backend=false
terraform test
```
