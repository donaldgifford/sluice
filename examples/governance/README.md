# Reference approved-versions pipeline

A starting point for the repository that governs a sluice mirror: the manifest
of approved provider versions, and the workflows that plan it on every pull
request, apply it on merge, and check every day that the bucket still matches
it. Create your governance repository by copying this directory to its root,
then edit `approved-providers/mirror.hcl` for your bucket.

This repository's CI runs the same scripts against LocalStack, so the copy you
take has been exercised end to end.

## Layout

```text
approved-providers/     the manifest: mirror block plus one file per namespace
  mirror.hcl
  hashicorp.hcl         includes the permanent canary, hashicorp/null
keys/hashicorp.asc      HashiCorp's current signing key (see mirror.hcl)
renovate/               Renovate configs: inflow for this repo, outflow for
                        consumer repos (see renovate/README.md)
scripts/
  sluice-apply.sh       apply with retry, conflict re-plan, and run attestation
  sluice-drift.sh       the daily backstop: plan, then open, update, or close
                        one drift issue
.github/workflows/
  sluice-plan.yml       plan on pull request: one sticky comment
  sluice-apply.yml      apply on merge to main
  sluice-drift.yml      daily drift backstop
```

## How a version gets in

1. Someone (or Renovate, with [`renovate/governance.json`](renovate/README.md))
   opens a PR adding a version to `approved-providers/`.
2. `sluice-plan` validates and plans it with read-only credentials and comments
   the diff. Exit 2, changes present, is a passing check.
3. Review and merge: the merge is the approval.
4. `sluice-apply` fetches, verifies, signs, and publishes under the publisher
   identity, then writes a signed run record under `_meta/runs/`.
5. `sluice-drift` re-plans daily; anything other than an empty plan is
   out-of-band change and opens an issue.

Yanking is the same flow: remove the version from the list.

## Identities

Two identities, and nothing else ever writes the bucket:

| Identity  | Used by                       | Bucket permissions                                                 |
| --------- | ----------------------------- | ------------------------------------------------------------------ |
| Planner   | `sluice-plan`, `sluice-drift` | `s3:ListBucket`, `s3:GetObject`                                    |
| Publisher | `sluice-apply`                | `s3:ListBucket`, `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject` |

The exact policies are the mirror-bucket example's `planner_policy_json` and
`publisher_policy_json` outputs
([`examples/terraform/mirror-bucket`](../terraform/mirror-bucket)); the bucket
contract behind them, including the reserved `_meta/` prefix the run records go
to, is
[`docs/mirror-bucket-requirements.md`](../../docs/mirror-bucket-requirements.md).

On AWS, the publisher is an IAM role that only this repository's `main` branch
can assume. Its trust policy conditions on the GitHub OIDC token:

```json
{
  "Effect": "Allow",
  "Principal": {
    "Federated": "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com"
  },
  "Action": "sts:AssumeRoleWithWebIdentity",
  "Condition": {
    "StringEquals": {
      "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
      "token.actions.githubusercontent.com:sub": "repo:<org>/<repo>:environment:mirror-publish"
    }
  }
}
```

Because `sluice-apply` runs in the `mirror-publish` environment, GitHub issues
its token with the subject `repo:<org>/<repo>:environment:mirror-publish`, not
`repo:<org>/<repo>:ref:refs/heads/main`. Restrict that environment to the `main`
branch (Settings → Environments → Deployment branches) so the condition still
means "main only", with the deployment log as a bonus. If you drop the
environment, condition on `repo:<org>/<repo>:ref:refs/heads/main` instead. The
[publisher-role example](../terraform/publisher-role-github-oidc) creates the
role with the `:ref:` form; with the environment, change its `sub` condition to
the environment form above.

The planner role trusts pull requests too (`repo:<org>/<repo>:pull_request`) and
the scheduled drift run on `main`. Fork pull requests get no OIDC token, so they
cannot plan a private bucket; see
[the plan-comment action](../../actions/plan-comment/README.md#fork-pull-requests).

Run records are signed keyless by default, with the apply workflow's OIDC
identity, so the runner needs to reach Sigstore (Fulcio and Rekor). Set
`SLUICE_COSIGN_KEY` to a KMS key URI to sign with a key instead.

## Concurrency

`sluice-apply` and `sluice-drift` share the concurrency group `sluice-mirror`
with `cancel-in-progress: false`: runs queue, and none is cancelled mid-flight.
Combined with sluice's conditional `index.json` writes, that is the
single-writer guarantee. GitHub keeps at most one running and one pending run
per group, so if a third run arrives while one is pending, the pending one is
dropped; the run that goes ahead applies the newest manifest, so no approved
change is lost. Pull request plans only read, so they use a per-PR group where
the newest push wins.

## Failure handling

| Situation                        | What `sluice-apply.sh` does                                                              |
| -------------------------------- | ---------------------------------------------------------------------------------------- |
| Registry outage, transient error | Retries with exponential backoff (`APPLY_ATTEMPTS`, `APPLY_BACKOFF_SECONDS`), then fails |
| Conflict: exit 3                 | No retry. Re-plans, puts the fresh diff in the job summary, fails for a human            |
| Any failure                      | The mirror keeps serving what it had: `index.json` is written last                       |

Every try writes a signed record under `_meta/runs/` (`<run>-<attempt>`, then
`-r2`, `-r3` for retries), with the outcome `applied`, `no_changes`, `conflict`,
or `failed`. Verify one with:

```sh
cosign verify-blob-attestation \
  --certificate-identity-regexp '^https://github.com/<org>/<repo>/' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --type https://github.com/donaldgifford/sluice/apply-run/v1 \
  --bundle 1234567890-1.json.sigstore.json --new-bundle-format 1234567890-1.json
```

## Drift

`sluice-drift` plans `main` against the bucket every day. Only `sluice-apply`
writes the mirror, so a non-empty plan is out-of-band change: the run fails, one
issue labeled `sluice-drift` is opened (or its body updated with the latest
diff), and `SLUICE_ALERT_WEBHOOK_URL`, if set, receives a Slack-style
`{"text": ...}` POST. When a later plan is empty, the issue closes itself.

## Backend profiles

The workflows are backend-neutral. Repository variables pick the backend,
credentials, and runner:

| Variable                    | AWS S3 (default)                | Garage / S3-compatible                       |
| --------------------------- | ------------------------------- | -------------------------------------------- |
| `SLUICE_S3_ENDPOINT`        | unset                           | `https://garage.internal:3900`               |
| `SLUICE_S3_PATH_STYLE`      | unset                           | `true`                                       |
| `SLUICE_AUTH`               | unset (OIDC roles)              | `static-keys`                                |
| `SLUICE_PLANNER_ROLE_ARN`   | the planner role                | unset                                        |
| `SLUICE_PUBLISHER_ROLE_ARN` | the publisher role              | unset                                        |
| `SLUICE_AWS_REGION`         | the bucket's region             | the region Garage is configured with         |
| `SLUICE_ALLOW_UNVERSIONED`  | unset                           | `true` (no conditional writes or versioning) |
| `SLUICE_RUNS_ON`            | unset: `["self-hosted", "vpc"]` | a JSON label list that reaches Garage        |
| `SLUICE_COSIGN_KEY`         | unset: keyless                  | unset, or a key reference                    |

With `SLUICE_AUTH=static-keys`, set the secrets `SLUICE_PLANNER_ACCESS_KEY_ID`,
`SLUICE_PLANNER_SECRET_ACCESS_KEY`, `SLUICE_PUBLISHER_ACCESS_KEY_ID`, and
`SLUICE_PUBLISHER_SECRET_ACCESS_KEY`. S3-compatible backends have no OIDC
equivalent, so the publisher key is a long-lived secret: scope it to the
`mirror-publish` environment. Without conditional writes the single-writer
guarantee rests on the concurrency group alone; see DESIGN-0005.

## Upgrading sluice

`SLUICE_VERSION` and the `@v0.3.0` action refs are pinned in each workflow. Bump
them together.
