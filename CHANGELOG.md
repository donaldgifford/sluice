# Changelog

All notable changes to this project are documented here. The format is
based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and
this project adheres to [Semantic Versioning](https://semver.org/).
## [unreleased]

### Documentation

- Check off the Aqua-Registry entry in IMPL-0004

## [0.3.1] - 2026-12-17

### Miscellaneous Tasks

- *(release)* Attest build provenance for archives and checksums

## [0.3.0] - 2026-12-16

### Features

- *(actions)* Add a setup action that installs a verified sluice and cosign
- *(schema)* Publish the plan --json JSON Schema and validate real output against it
- *(render-plan)* Render plan --json as Markdown tables per provider
- *(actions)* Add the plan-comment action with a sticky PR comment
- *(apply)* Attest each CI run under _meta/runs with --attest-run
- *(examples)* Add the governance repo skeleton with the hashicorp/null canary
- *(examples)* Add the reference plan, apply, and drift workflows
- *(examples)* Add inflow and outflow Renovate configs for the mirror

### Documentation

- *(impl)* Audit the CLI pipeline against DESIGN-0003
- *(design)* Amend DESIGN-0003 for archives-only releases on GitHub Releases
- Document GitHub Releases install and publish the release signing key
- *(impl)* Defer adding sluice to the internal tool registry
- Document the manual, verified install for non-Actions CI
- List actions/ and examples/ in the layout
- Close out Phase 3 of IMPL-0004
- Close out Phase 4 of IMPL-0004 and defer Phases 5 and 6
- Record a green just ci for IMPL-0004

### Testing

- *(planmd)* Golden-file tests for the Markdown plan renderer
- *(examples)* Dry-run the Renovate configs against fixtures

### Miscellaneous Tasks

- Exercise the setup action on Linux and macOS and against tampered releases
- Plan an add and a yank in the plan-comment job; close out Phase 2
- Run the reference governance pipeline end to end on LocalStack

## [0.2.0] - 2026-12-15

### Features

- *(publish)* Replace _retired/ with _quarantine/ and migrate legacy keys
- *(publish)* Quarantine yanked artifacts on every backend
- *(publish)* Write a quarantine record for each yanked version
- *(publish)* Remove yanked zips and signatures from serving keys
- *(publish)* Finish interrupted yanks on the next apply
- *(publish)* Emit a quarantine audit line per moved object
- *(plan)* Ignore reserved keys and list quarantined versions in verbose
- *(examples)* Scaffold the mirror-bucket Terraform example
- *(examples)* Add versioning, SSE-S3, public access block, ownership
- *(examples)* Build the bucket policy from plan-time ARNs
- *(examples)* Allow anonymous mirror reads through the VPC endpoint
- *(examples)* Never serve reserved keys to anonymous readers
- *(examples)* Deny non-TLS requests to the mirror bucket
- *(examples)* Split delete protection into version and marker denies
- *(examples)* Guard the bucket policy against mutation outside admins
- *(examples)* Validate bucket name, endpoint IDs, and principal ARNs
- *(examples)* Output mirror_url and publisher and planner policies
- *(examples)* Add an optional GitHub OIDC publisher role example

### Bug Fixes

- *(e2e)* Run the post-yank init in a fresh directory

### Documentation

- *(impl)* Draft plans for workstreams 2-4
- *(impl)* Record open-question answers for workstreams 2-4
- *(impl)* Resolve quarantine mechanism as move to _quarantine/
- Inventory the storage surface sluice needs from a bucket
- Inventory reserved key prefixes in the bucket contract
- Define publisher, planner, and reader profiles and bucket features
- Document the mirror serving contract
- Record the delete conflict and its quarantine resolution
- *(design)* Amend DESIGN-0002 for the example home and split delete deny
- *(spec)* Correct the publisher and planner permission sets
- *(roadmap)* Move workstream 2 into this repo
- Specify quarantine-on-yank across the spec and designs
- *(publish)* Document quarantine and reserved prefixes in package docs
- *(examples)* Add the mirror-bucket README with usage and recipes
- *(impl)* Record that .tf files need no SPDX headers
- *(impl)* Record the example suite passing under Terraform and OpenTofu
- *(impl)* Close out Phase 4 and defer Phase 5 live AWS checks
- *(impl)* Drop live AWS and Garage checks and complete IMPL-0003

### Testing

- *(publish)* Re-approval re-fetches from upstream, never from quarantine
- Cover quarantine in the LocalStack suite and the e2e yank leg
- *(examples)* Assert each mirror-bucket policy statement from the decoded plan
- *(examples)* Cover mirror-bucket conditional statements and variable validation
- *(examples)* Assert the mirror URL shape and the bucket's non-policy posture
- *(e2e)* Create the e2e bucket from the mirror-bucket example

### Miscellaneous Tasks

- *(just)* Add tf-fmt, tf-validate, and tf-test and fold them into lint and ci
- Fmt-check, validate, and test the Terraform examples under Terraform and OpenTofu
- *(docz)* Regenerate .docz.yaml for docz v2 and scaffold docs/runbook

## [0.1.0] - 2026-12-08

### Features

- *(config)* Add mirror endpoint and path_style for S3-compatibles
- *(cli)* Add s3-endpoint overrides with flags-beat-env-beats-HCL precedence
- *(cli)* Wire S3-compatible endpoint into bucket construction
- *(publish)* Add backend capability probe with scratch-key round trip
- *(apply)* Fail-closed degraded mode with opt-in flag and retire
- *(test)* Generalize S3 seam, add Garage degraded suite and e2e runbook

### Documentation

- *(design)* Resolve DESIGN-0005 open questions all-(a), start IMPL-0002
- *(design)* Source serving origin from mirror_url override, scope to sandbox-free legs
- *(spec)* Document mirror endpoint surface and backend precedence
- *(impl)* Record just-ci license-check blocker
- *(impl)* Clear license-check blocker, scope canary as post-merge

## [0.0.3] - 2026-12-08

### Bug Fixes

- *(ci)* Avoid grep -q on pipes under pipefail

## [0.0.2] - 2026-10-21

### Documentation

- *(design)* Mark DESIGN-0001 Implemented for v0.0.1
- *(design)* Record s3 family reuse analysis in DESIGN-0002
- *(design)* Fold OIDC-out-of-band assumption into DESIGN-0002
- *(design)* Add DESIGN-0005 and IMPL-0002 for S3-compatible backends

### Miscellaneous Tasks

- Update docz config and renovate config

## [0.0.1] - 2026-09-14

### Features

- *(config)* Add manifest model and curated platform matrix
- *(config)* Add HCL loader with merged-body semantics
- *(config)* Reject duplicate provider labels across merged files
- *(config)* Implement the full semantic validation rule set
- *(cli)* Wire the cobra command tree with validate end to end
- *(config)* Close Phase 1 with style-review fixes and rule-table audit
- *(mirror)* Add protocol types and desired-state expansion
- *(mirror)* Add the pure diff engine with deterministic ordering
- *(export)* Emit the canonical JSON projection of the approved set
- *(bootstrap)* Seed a validating manifest from fleet lock files
- *(hash)* H1 provider zip hashing via dirhash
- *(registry)* Client scaffolding and download metadata resolution
- *(registry)* GPG verification of SHA256SUMS and strict sums parsing
- *(registry)* Streamed size-bounded zip download with SHA-256 verify
- *(registry)* Bounded retry with backoff and clean cancellation
- *(registry)* FetchVerified orchestration and httptest fake registry
- *(publish)* Bucket interface, S3 adapter, and actual-state reader
- *(cli)* Implement sluice plan with json golden and exit contract
- *(publish)* Cosign signer with fail-closed preflight
- *(publish)* Applier — ordered, conditional, idempotent, audited
- *(cli)* Implement sluice apply with confirmation and full wiring
- *(registry)* Verify against refreshed signing keys, with an expiry override

### Bug Fixes

- *(deps)* Bump cloudflare/circl to v1.6.3 for GO-2026-4550
- *(registry)* Close Phase 3 with security and style review hardening
- *(registry)* Decode signing keys from gpg_public_keys, not gpg_keys
- *(registry)* Refuse a refreshed key that would drop a revocation

### Refactor

- *(cli)* Close Phase 2 with style-review fixes
- Close Phase 4 with style-review fixes

### Documentation

- Green the markdown lint baseline
- Rewrite the README around real commands and close the Phase 5 audit
- *(impl)* Record Phase 5 status and the one unverified criterion
- *(impl)* Record Phase 5 verified green in CI
- *(impl)* Mark IMPL-0001 as completed

### Testing

- *(registry)* Tampered-fixture fail-closed suite
- *(publish)* Add LocalStack integration suite behind the integration tag
- *(e2e)* Verify against the committed HashiCorp key by default

### Miscellaneous Tasks

- *(dependabot)* Initialize dependabot
- Consolidate markdownlint config, prune stale scaffold refs
- Lint shell scripts as part of just lint
- *(deps)* Bump golang.org/x/crypto to v0.54.0
- Pin trufflehog to a ref that resolves
- *(deps)* Bump golang.org/x/mod to v0.41.0 and go to 1.26.8
- *(deps)* Bump golang.org/x/crypto to v0.57.0

