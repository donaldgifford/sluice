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
