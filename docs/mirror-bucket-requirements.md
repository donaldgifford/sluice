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
