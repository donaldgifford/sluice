# Mirror Bucket Requirements

What a bucket must provide for `sluice` to publish to it and for Terraform or
OpenTofu to install from it. This is the contract the example under
`examples/terraform/mirror-bucket/` implements; any other bucket (your own
module, a hand-built bucket, an S3-compatible store) works if it meets the same
contract.

Everything here is derived from the code, not the design docs. When the two
disagree, the code wins and this file is the record.

## Storage surface

`sluice` touches storage only through the `Bucket` interface
(`internal/publish/bucket.go`). Its S3 adapter (`internal/publish/s3.go`, built
by `cmd/sluice/bucket.go`) makes exactly four API calls:

| `Bucket` method | S3 API call                                          | IAM action        |
| --------------- | ---------------------------------------------------- | ----------------- |
| `Get`           | `GetObject`                                          | `s3:GetObject`    |
| `Put`           | `PutObject`, optionally `If-Match` / `If-None-Match` | `s3:PutObject`    |
| `Delete`        | `DeleteObject` (no version ID)                       | `s3:DeleteObject` |
| `List`          | `ListObjectsV2`, paginated                           | `s3:ListBucket`   |

Notes:

- Conditional writes use the same `s3:PutObject` action; there is no separate
  permission for `If-Match` or `If-None-Match`.
- `Delete` never passes a version ID, so `s3:DeleteObjectVersion` is never
  needed. On a versioned bucket a delete only writes a delete marker.
- `sluice` never calls `GetBucketLocation`, `GetBucketVersioning`, `CopyObject`,
  or any bucket-configuration API. The region comes from the manifest, and the
  capability probe infers versioning from write behavior.
- `ListObjectsV2` runs over the whole bucket (empty prefix) on every `plan` and
  `apply`, to discover mirrored providers that are no longer in the manifest.

## Reserved prefixes

Provider content lives at `<hostname>/<namespace>/<type>/...`, the network
mirror protocol's layout. Every key `sluice` writes outside that layout starts
with `_`, which no registry hostname can, so reserved keys never collide with
provider content.

| Prefix           | Written by                                                   | When                                                   | Contents                                                      |
| ---------------- | ------------------------------------------------------------ | ------------------------------------------------------ | ------------------------------------------------------------- |
| `_sluice/probe/` | capability probe (`internal/publish/probe.go`)               | every `apply` after confirmation, and `plan --verbose` | one random scratch key per run, written then deleted          |
| `_retired/`      | `retire` in `internal/publish/apply.go`                      | yanks on degraded (unversioned) backends only          | copies of yanked version documents, zips, and signing outputs |
| `_meta/`         | run-level apply attestation (IMPL-0004, not yet implemented) | every apply, once implemented                          | one signed evidence object per CI run                         |

IMPL-0003 Phase 2 replaces `_retired/` with `_quarantine/` and uses it on every
backend: a yank moves the version document, zips, and signing outputs there with
a quarantine record. Buckets should reserve `_quarantine/` now.

Anonymous readers must never reach any `_`-prefixed key. Terraform never
requests them, and serving them would expose yanked artifacts, attestation
contents, and probe scratch data. The bucket policy scopes the anonymous read to
exclude them.

`plan --verbose` runs the probe, so it writes and deletes under
`_sluice/probe/`. A read-only identity must run `plan` without `--verbose`, or
be granted `s3:PutObject` and `s3:DeleteObject` on `_sluice/probe/*`.

## Role profiles

Three identities touch the bucket. Each needs exactly the actions below, all
scoped to the mirror bucket (`arn:aws:s3:::<bucket>` for `s3:ListBucket`,
`arn:aws:s3:::<bucket>/*` for the object actions).

### Publisher (`sluice apply`)

The CI identity that runs `apply` on merge. On AWS this is the GitHub OIDC role
provisioned out of band; on S3-compatible backends it is a static access key.

| Action            | Why                                                                                    |
| ----------------- | -------------------------------------------------------------------------------------- |
| `s3:ListBucket`   | discovery of mirrored providers                                                        |
| `s3:GetObject`    | reading indexes and version documents; reading artifacts to copy them on yank          |
| `s3:PutObject`    | zips, signing outputs, version documents, conditional index writes, probe, yank copies |
| `s3:DeleteObject` | removing yanked artifacts from serving keys; deleting the probe scratch key            |

The publisher must not hold `s3:DeleteObjectVersion`, any bucket-policy action,
or any bucket-configuration action. On a versioned bucket its deletes only write
delete markers, so nothing it does destroys data.

### Planner (`sluice plan`, drift backstop)

Read-only. Used for PR plans and the daily drift backstop.

| Action          | Why                                   |
| --------------- | ------------------------------------- |
| `s3:ListBucket` | discovery of mirrored providers       |
| `s3:GetObject`  | reading indexes and version documents |

Run `plan` without `--verbose` under this identity (see
[Reserved prefixes](#reserved-prefixes)).

### Reader (Terraform and OpenTofu installs)

Anonymous. Terraform's network mirror client sends unauthenticated HTTPS `GET`
requests, so the bucket grants `s3:GetObject` to `Principal: "*"`, restricted
to:

- requests arriving through the declared VPC endpoints (`aws:sourceVpce`), so
  the grant is not public and Block Public Access stays fully on; and
- non-reserved keys only (no `_`-prefixed key is ever served).

The reader needs no `s3:ListBucket`: the protocol fetches known paths only.

## Bucket features

| Feature                      | Required for | Why                                                                                                                                       |
| ---------------------------- | ------------ | ----------------------------------------------------------------------------------------------------------------------------------------- |
| Object versioning            | full mode    | audit lines carry S3 version IDs, and deletes become recoverable delete markers. The probe treats a `Put` with no version ID as degraded. |
| Honored write preconditions  | full mode    | the conditional `index.json` write is the single-writer guarantee. The probe treats an ignored `If-None-Match` or `If-Match` as degraded. |
| SSE-S3 (or no encryption)    | all modes    | anonymous readers cannot decrypt SSE-KMS objects, so KMS encryption breaks every install.                                                 |
| HTTPS only                   | all modes    | Terraform validates `h1:` hashes but the transport must still be TLS; deny `aws:SecureTransport = false`.                                 |
| All four Block Public Access | AWS          | a policy conditioned on `aws:sourceVpce` is evaluated as non-public, so nothing needs to be relaxed.                                      |

A backend without versioning or with ignored preconditions runs in degraded
mode: `apply` refuses it unless `--allow-unversioned-backend` is passed (see
DESIGN-0005).

## Serving contract

The mirror is served by the bucket's regional S3 REST endpoint. No website
endpoint, CloudFront distribution, or proxy is involved on AWS.

The mirror URL is:

```text
https://<bucket>.s3.<region>.amazonaws.com/
```

The trailing slash is required: Terraform resolves protocol paths relative to
it. The example module outputs this exact value as `mirror_url`.

Consumers point Terraform or OpenTofu at it in their CLI configuration
(`.terraformrc`, `terraform.rc`, or the file named by `TF_CLI_CONFIG_FILE`):

```hcl
provider_installation {
  network_mirror {
    url = "https://org-tf-mirror.s3.us-east-1.amazonaws.com/"
  }
}
```

With no `direct {}` block, the mirror is the only provider source, which is the
point: an install of anything not approved fails.

The manifest names the same bucket and region in its `mirror` block, so `sluice`
publishes where Terraform reads:

```hcl
mirror {
  bucket    = "org-tf-mirror"
  region    = "us-east-1"
  platforms = ["linux_amd64", "darwin_arm64"]
}
```

On S3-compatible backends the manifest also sets `endpoint` and
`path_style = true`, and serving goes through an operator-run proxy instead of
the REST endpoint. See
[`runbooks/garage-mirror-e2e.md`](runbooks/garage-mirror-e2e.md) for the worked
Garage setup.

## Delete protection

DESIGN-0002 originally denied `s3:DeleteObject` to every principal. That cannot
work with `sluice` as built: a yank (`retract` in `internal/publish/apply.go`)
deletes the yanked `<version>.json`, and the capability probe deletes its
scratch key on every `apply`. Under an absolute delete deny, every yank and
every apply would fail.

Resolution (IMPL-0003 Open Question 1, 2026-12-08): yanks quarantine instead of
destroying anything, and delete protection is split by what each action can do.

- `s3:DeleteObject` is allowed to the publisher only. It removes yanked content
  from serving keys after copying it to `_quarantine/`, and removes probe
  scratch keys. On a versioned bucket it writes a delete marker; the previous
  version stays recoverable.
- `s3:DeleteObjectVersion` is denied to everyone outside an explicit break-glass
  list, which defaults to empty (an absolute deny). This is the only action that
  destroys bytes, so nothing the publisher does is irreversible.
- `s3:PutBucketPolicy` and `s3:DeleteBucketPolicy` are denied outside a policy
  admin list, so the delete protection cannot be quietly removed.

## Verification

What has been checked, and how:

| Check                                                    | Where                                                                                |
| -------------------------------------------------------- | ------------------------------------------------------------------------------------ |
| Every policy statement, compared whole after decode      | `examples/terraform/mirror-bucket/tests/policy.tftest.hcl`                           |
| Exception lists and the policy-mutation guard            | `examples/terraform/mirror-bucket/tests/conditionals.tftest.hcl`                     |
| Variable validation                                      | `examples/terraform/mirror-bucket/tests/validation.tftest.hcl`                       |
| Mirror URL, versioning, SSE-S3, public access block      | `examples/terraform/mirror-bucket/tests/bucket.tftest.hcl`                           |
| `sluice apply`, add then yank, then a mirror-only `init` | `just e2e terraform` / `just e2e tofu` on a bucket the example created in LocalStack |

The suites run under Terraform and OpenTofu against a mocked provider, in CI.
LocalStack does not evaluate bucket policy, and no live AWS run is planned: the
example's contract is the policy and settings it renders, which the suites pin.
