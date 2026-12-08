# Changelog

All notable changes to this project are documented here. The format is
based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and
this project adheres to [Semantic Versioning](https://semver.org/).
## [unreleased]

### Documentation

- *(impl)* Draft plans for workstreams 2-4
- *(impl)* Record open-question answers for workstreams 2-4
- *(impl)* Resolve quarantine mechanism as move to _quarantine/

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

