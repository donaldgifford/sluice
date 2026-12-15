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

1. Someone (or Renovate) opens a PR adding a version to `approved-providers/`.
2. `sluice-plan` validates and plans it with read-only credentials and comments
   the diff. Exit 2, changes present, is a passing check.
3. Review and merge: the merge is the approval.
4. `sluice-apply` fetches, verifies, signs, and publishes under the publisher
   identity, then writes a signed run record under `_meta/runs/`.
5. `sluice-drift` re-plans daily; anything other than an empty plan is
   out-of-band change and opens an issue.

Yanking is the same flow: remove the version from the list.
