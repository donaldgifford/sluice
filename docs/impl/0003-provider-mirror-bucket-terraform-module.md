---
id: IMPL-0003
title: "Provider Mirror Bucket Terraform Module"
status: Completed
author: Donald Gifford
created: 2026-12-08
---

<!-- markdownlint-disable-file MD024 MD025 MD041 -->

# IMPL-0003: Provider Mirror Bucket Terraform Module

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->

- [Objective](#objective)
- [Scope](#scope)
  - [In Scope](#in-scope)
  - [Out of Scope](#out-of-scope)
- [Implementation Phases](#implementation-phases)
  - [Phase 1: Requirements contract and design reconciliation](#phase-1-requirements-contract-and-design-reconciliation)
    - [Tasks](#tasks)
    - [Success Criteria](#success-criteria)
  - [Phase 2: Quarantine on yank](#phase-2-quarantine-on-yank)
    - [Tasks](#tasks-1)
    - [Success Criteria](#success-criteria-1)
  - [Phase 3: The example module](#phase-3-the-example-module)
    - [Tasks](#tasks-2)
    - [Success Criteria](#success-criteria-2)
  - [Phase 4: Tests and CI wiring](#phase-4-tests-and-ci-wiring)
    - [Tasks](#tasks-3)
    - [Success Criteria](#success-criteria-3)
  - [Phase 5: Live verification and handoff](#phase-5-live-verification-and-handoff)
    - [Tasks](#tasks-4)
    - [Success Criteria](#success-criteria-4)
- [File Changes](#file-changes)
- [Testing Plan](#testing-plan)
- [Dependencies](#dependencies)
- [Open Questions](#open-questions)
- [References](#references)
  <!-- markdownlint-restore -->
  <!--toc:end-->

<!--docz:objective:start-->

## Objective

Ship, in this repo, a bare-minimum Terraform example that provisions an AWS S3
bucket `sluice` can publish to and Terraform/OpenTofu can install from, together
with a written requirements contract that any mirror bucket must meet to work
with `sluice`. The example is a starting point to copy or fork, not a managed
module: it uses only `hashicorp/aws` resources and depends on no private module
family.

This narrows DESIGN-0002 (direction given 2026-12-08). The design placed the
module in the shared modules family as a wrapper over `internal/core`; this plan
delivers the same security posture as a standalone example here, and leaves a
shared-family wrapper to that repo if it is ever wanted (Open Question 8).

**Implements:** DESIGN-0002 (program context: `docs/roadmap.md`, workstream 2)

<!--docz:objective:end-->

<!--docz:scope:start-->

## Scope

<!--docz:in-scope:start-->

### In Scope

- A requirements contract (`docs/mirror-bucket-requirements.md`) derived from
  what the code actually calls: bucket features, the IAM actions each role
  needs, reserved key prefixes, and the serving URL shape.
- A copy-pasteable example at `examples/terraform/mirror-bucket/`: bucket,
  versioning, SSE-S3, all-true public access block, the bucket policy, and the
  `mirror_url` output.
- Reconciling the delete-deny statement in DESIGN-0002 with `sluice apply`,
  which deletes objects on yank and during the capability probe (Open Question
  1).
- Sandbox-free verification in CI: format, validate, and plan-level assertions
  on the rendered policy, for both Terraform and OpenTofu.
- Amendments to DESIGN-0002, `docs/roadmap.md`, and `docs/sluice-spec.md` so
  they match what ships.

<!--docz:in-scope:end-->

<!--docz:out-of-scope:start-->

### Out of Scope

- A versioned, registry-published module, or the shared-family wrapper over
  `internal/core`.
- IAM resources. The publisher role stays out of band, as DESIGN-0002 resolved;
  the example ships the policy text, not the role (Open Question 4).
- The VPC endpoint, the CloudTrail trail and its data-event selectors, and the
  access-log sink bucket. These are inputs or account-level configuration.
- Non-AWS backends. Garage is covered by `docs/runbooks/garage-mirror-e2e.md`;
  the requirements contract links to it.
- The platform-account root module and the Atlantis apply (roadmap workstream
  5).

<!--docz:out-of-scope:end-->
<!--docz:scope:end-->

## Implementation Phases

Each phase builds on the previous one. A phase is complete when all its tasks
are checked off and its success criteria are met.

---

<!--docz:phase:start-->

### Phase 1: Requirements contract and design reconciliation

Write down what `sluice` needs from a bucket before writing any HCL, and fix the
places where DESIGN-0002 and the spec disagree with the code.

<!--docz:tasks:start-->

#### Tasks

- [x] Inventory the storage surface from code: the `Bucket` interface
      (`internal/publish/bucket.go`) and its S3 adapter (`cmd/sluice/bucket.go`)
      — `GetObject`, `PutObject` with `If-Match` / `If-None-Match`,
      `DeleteObject`, and list. Record the exact IAM action for each call.
- [x] Inventory reserved prefixes and who writes them: `_sluice/probe/`
      (capability probe, on every `apply` and `plan --verbose`), `_retired/`
      (degraded backends only), and `_meta/` (run-level attestations,
      IMPL-0004).
- [x] Write `docs/mirror-bucket-requirements.md` with three role profiles:
      publisher (`apply`), planner (`plan` and the drift backstop, read-only),
      and reader (anonymous Terraform installs). Include the bucket features
      each mode needs: versioning for full mode, honored write preconditions,
      SSE-S3 (anonymous reads cannot decrypt SSE-KMS), HTTPS only.
- [x] Document the serving contract: REST endpoint with a trailing slash, the
      `provider_installation { network_mirror { url = ... } }` block, and the
      matching `mirror` block in the manifest.
- [x] Record the delete conflict and its resolution (quarantine, Open Question
      1): `retract` (`internal/publish/apply.go`) deletes `<version>.json` on
      yank and the probe deletes its scratch key, while DESIGN-0002's
      `DenyObjectDeletion` denies `s3:DeleteObject` to every principal.
- [x] Amend DESIGN-0002: new home and shape, the corrected delete statement, and
      the wrapper-shape open question closed as superseded.
- [x] Correct `docs/sluice-spec.md` "AWS auth" (currently "Put/Get/List, no
      delete") to match the resolved permission set.
- [x] Update the workstream 2 row and deliverables map in `docs/roadmap.md`.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- Every S3 call in `cmd/sluice/bucket.go` maps to an IAM action listed in the
  requirements doc, and no listed action is unused by the code.
- DESIGN-0002, the spec, and the requirements doc give the same answer on
  whether the publisher may delete.
- The requirements doc states which reserved prefixes anonymous readers must
  never reach.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->

### Phase 2: Quarantine on yank

Change what a yank does in `sluice` so that nothing is destroyed and nothing
yanked stays installable. Today a yank rewrites `index.json`, deletes
`<version>.json`, and leaves the zips and signatures in place at their original,
still-fetchable keys; only degraded backends copy anything aside (to
`_retired/`). Per Open Question 1, a yank moves everything to `_quarantine/` on
every backend.

<!--docz:tasks:start-->

#### Tasks

- [x] Amend the yank semantics in DESIGN-0001, the `apply` section and yank
      runbook in `docs/sluice-spec.md`, and DESIGN-0005's `_retired/` decision,
      so one quarantine behavior covers every backend.
- [x] Replace `_retired/` with `_quarantine/` as the single prefix, and migrate
      any objects an existing degraded mirror already holds under `_retired/`.
- [x] Extend `retract` (`internal/publish/apply.go`) to quarantine in every
      mode: copy the version document, each platform zip, and its signing
      outputs under the quarantine prefix at the same relative key.
- [x] Write a quarantine record next to them: provider, version, platforms,
      `h1:` and SHA-256 per platform, authorizing commit, and timestamp. This
      record is how `sluice` tracks what is quarantined.
- [x] Remove the originals from the serving path after the copies are confirmed:
      the version document and, new in this change, the zips and signatures.
- [x] Keep the ordering safe and re-runnable: conditional index rewrite first,
      then copy, then remove. A failed run converges on retry and never leaves a
      version listed but missing.
- [x] Emit a `quarantine` audit line per artifact with source key, destination
      key, and version IDs.
- [x] Make `plan` and the drift backstop ignore reserved `_`-prefixed keys, and
      surface quarantined versions in `plan --verbose`.
- [x] Define re-approval: adding a quarantined version back to the manifest
      re-fetches and re-verifies from upstream; it never restores from
      quarantine.
- [x] Unit tests with the fake bucket, a LocalStack integration test, and an e2e
      case: after a yank, `init` pinned to the yanked version fails and the old
      zip URL no longer resolves.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- After a yank, every byte of the yanked version exists under the quarantine
  prefix with a record, and none of it is reachable at a serving key.
- The same behavior holds on AWS, LocalStack, and Garage. LocalStack verified
  (integration suite and e2e yank leg, 2026-12-08). Live AWS and Garage runs
  were dropped (2026-12-08): sluice drives all three through the same AWS SDK S3
  calls, and the LocalStack legs exercise them.
- An interrupted yank completes on re-run with no manual cleanup.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->

### Phase 3: The example module

The smallest configuration that produces a serving-ready bucket with the
DESIGN-0002 posture.

<!--docz:tasks:start-->

#### Tasks

- [x] Create `examples/terraform/mirror-bucket/` with `versions.tf` (minimum
      Terraform/OpenTofu and `hashicorp/aws` constraints), `main.tf`,
      `policy.tf`, `variables.tf`, and `outputs.tf`.
- [x] `main.tf`: `aws_s3_bucket`, `aws_s3_bucket_versioning` (enabled), SSE-S3
      encryption configuration, `aws_s3_bucket_public_access_block` with all
      four settings true, and bucket-owner-enforced ownership controls.
- [x] `policy.tf`: build the policy with `jsonencode` and construct ARNs from
      `var.bucket_name`, so the rendered JSON is known at plan time and testable
      without credentials.
- [x] Statement `AllowMirrorReadFromVPCE`: `Principal: "*"`, `s3:GetObject`,
      condition `aws:sourceVpce` in `var.vpc_endpoint_ids`.
- [x] Scope the anonymous read so reserved prefixes (`_quarantine/`, `_sluice/`,
      `_meta/`) are never served.
- [x] Statement `DenyInsecureTransport`: deny all actions when
      `aws:SecureTransport` is false.
- [x] Delete protection per Open Question 1: deny `s3:DeleteObjectVersion` to
      everyone outside the break-glass list, and deny `s3:DeleteObject` to
      everyone except `publisher_principal_arns`. Include the break-glass
      rendering rule from DESIGN-0002 (unconditional deny when the exception
      list is empty, since an empty `NotIn` is invalid IAM).
- [x] Statement `DenyPolicyMutation`: deny `s3:PutBucketPolicy` and
      `s3:DeleteBucketPolicy` outside `var.policy_admin_principal_arns`; default
      on, switchable.
- [x] Variables with validation: `bucket_name`, `vpc_endpoint_ids` (non-empty,
      `vpce-` prefixed), the principal ARN lists, `tags`. Scope the rest per
      Open Question 3.
- [x] Outputs: `bucket_id`, `bucket_arn`, `mirror_url` (trailing slash), and the
      publisher policy output per Open Question 4.
- [x] `README.md`: what it creates, what it deliberately does not, a copy-paste
      module call, the `.terraformrc` snippet, the manifest `mirror` block, and
      extension recipes for anything left out of the minimal surface (Object
      Lock, noncurrent-version transition, access logging, cross-account
      publisher).
- [x] A second small example, `examples/terraform/publisher-role-github-oidc/`:
      an IAM role with a GitHub OIDC trust policy locked to one repo and ref,
      with `publisher_policy_json` attached. Optional, separate from the bucket
      example, for users who want the role created for them.
- [x] SPDX headers on the `.tf` files if the license check covers them. It does
      not: `license-check` runs go-licenses over Go dependencies and goheader
      covers `.go` files only, so no headers were added.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- `terraform validate` and `tofu validate` pass on the example with only
  `bucket_name` and `vpc_endpoint_ids` set.
- The rendered bucket policy contains exactly the agreed statements, each with a
  stable `Sid`.
- A reader can go from the README to a working `network_mirror` URL without
  opening DESIGN-0002.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->

### Phase 4: Tests and CI wiring

Prove the posture on every PR without an AWS account.

<!--docz:tasks:start-->

#### Tasks

- [x] Pin `terraform` and `opentofu` in `mise.toml` with Renovate annotations
      (the e2e script currently runs them in containers only).
- [x] Add `just` targets: `tf-fmt` (check), `tf-validate`, `tf-test`; fold them
      into `just lint` and `just ci` so local and CI stay identical.
- [x] Write plan-level tests per Open Question 5: decode the rendered policy and
      assert statement by statement, never by string match.
- [x] Cover the conditional renders: break-glass list empty vs populated,
      `DenyPolicyMutation` on vs off, and variable-validation failures.
- [x] Assert `mirror_url` format (HTTPS, regional REST endpoint, trailing slash)
      and the non-policy posture: versioning enabled, SSE-S3, public access
      block all true.
- [x] Run the suite under both Terraform and OpenTofu (Open Question 6).
- [x] Add the CI job to `ci.yml`; confirm the license and secret scanners accept
      the new tree.
- [x] Optional LocalStack leg: create the e2e bucket from the example instead of
      the script's ad-hoc create, to prove `sluice apply` plus a real `init`
      against a bucket the example produced. LocalStack does not enforce bucket
      policy, so this proves shape, not access control.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- `just ci` is green locally and in CI with the new targets included. (Verified
  locally; the CI run follows the PR.)
- Removing or weakening any policy statement fails a test. (Each statement is
  compared whole against its expected object, and the default Sid list is
  asserted exactly.)
- No test needs AWS credentials. (Every suite uses `mock_provider "aws"`.)

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->

### Phase 5: Live verification and handoff

Policy evaluation is the one thing LocalStack cannot prove. The live checks were
dropped on review (2026-12-08): the example is the AWS provider's own S3
resources, and the `terraform test` suites pin every rendered statement and
setting, which is the contract this example owns. IAM evaluation itself is AWS's
to prove, not the example's.

<!--docz:tasks:start-->

#### Tasks

- [x] Dropped (out of scope) — Apply the example in a sandbox account with a
      real VPC endpoint.
- [x] Dropped (out of scope) — Reader checks: anonymous `GET` of `index.json`
      succeeds through the VPCE, fails off-VPCE, and fails over plain HTTP.
- [x] Dropped (out of scope) — Publisher checks with the documented policy
      attached to a role: `sluice plan`, `apply` (add), and `apply` (yank) all
      succeed, and the probe reports full mode.
- [x] Dropped (out of scope) — Integrity checks: deleting an object version is
      denied to the publisher; a yanked `<version>.json` is still recoverable as
      a noncurrent version; `PutBucketPolicy` is denied outside the admin list.
- [x] Dropped (out of scope) — Run the e2e init oracle against the real bucket:
      an `init` whose only provider source is `mirror_url`.
- [x] Record results in the requirements doc; flip DESIGN-0002 to Implemented
      and this plan to Completed; `docz update`.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- Every reader, publisher, and integrity check above has a recorded result.
  (Recorded as dropped; the plan-level suites cover the rendered policy.)
- A full add-then-yank cycle completes against a bucket built from the
  unmodified example. (Met on LocalStack: the e2e script applies the example
  as-is, plus a provider endpoint override, then adds and yanks.)

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:file-changes:start-->

## File Changes

| File                                             | Action | Description                                        |
| ------------------------------------------------ | ------ | -------------------------------------------------- |
| `docs/mirror-bucket-requirements.md`             | Create | Bucket contract: features, IAM per role, prefixes  |
| `examples/terraform/mirror-bucket/*.tf`          | Create | The example: bucket, posture, policy, outputs      |
| `examples/terraform/mirror-bucket/README.md`     | Create | Usage, copy-paste snippets, extension recipes      |
| `examples/terraform/mirror-bucket/tests/`        | Create | Plan-level assertions on the rendered policy       |
| `examples/terraform/publisher-role-github-oidc/` | Create | Optional role with GitHub OIDC trust               |
| `internal/publish/apply.go` + tests              | Modify | Quarantine on yank                                 |
| `justfile`                                       | Modify | `tf-fmt`, `tf-validate`, `tf-test`; wire into `ci` |
| `mise.toml`                                      | Modify | Pin `terraform` and `opentofu`                     |
| `.github/workflows/ci.yml`                       | Modify | Terraform example job                              |
| `docs/design/0002-provider-mirror-bucket-*.md`   | Modify | New home, corrected delete statement               |
| `docs/sluice-spec.md`                            | Modify | Publisher permission set                           |
| `docs/roadmap.md`                                | Modify | Workstream 2 row and deliverables map              |
| `scripts/e2e.sh`                                 | Modify | Optional: bucket from the example                  |

<!--docz:file-changes:end-->

<!--docz:testing:start-->

## Testing Plan

- [x] `fmt -check` and `validate` on the example, under Terraform and OpenTofu.
- [x] Plan-level tests asserting each policy statement, both break-glass
      renders, and the `DenyPolicyMutation` toggle.
- [x] Variable validation tests (empty `vpc_endpoint_ids`, malformed IDs).
- [x] Requirements doc cross-checked against the S3 calls in
      `cmd/sluice/bucket.go`.
- [x] Quarantine tests: unit, LocalStack integration, and the e2e yank case.
- [x] `validate` on the OIDC publisher-role example.
- [x] `just ci` green with the new targets.
- [x] Dropped (out of scope) — Live policy-evaluation checks in a sandbox
      account (Phase 5, deferred).

<!--docz:testing:end-->

<!--docz:dependencies:start-->

## Dependencies

- The `sluice` release that carries Phase 2, before the example's delete
  protection can be verified end to end.
- IMPL-0004 for the `_meta/` prefix: if run-level attestations are written
  there, the publisher policy must allow it.
- A sandbox AWS account with a VPC endpoint, for Phase 5 only.
- `mock_provider` support in the pinned Terraform and OpenTofu versions, if Open
  Question 5 lands on (a). Confirm at the start of Phase 4.

<!--docz:dependencies:end-->

## Open Questions

1. **Yanks should quarantine, not delete (direction given 2026-12-08). Which
   mechanism?** A yank today rewrites `index.json`, deletes `<version>.json`,
   and leaves the zips in place and still fetchable by URL. Quarantine has to
   take the version out of the serving path while keeping every byte, and
   `sluice` has to be able to tell what is quarantined.

   **Resolved (2026-12-08): (a).** Move to `_quarantine/`. The publisher keeps
   `s3:DeleteObject` (delete markers only on a versioned bucket),
   `s3:DeleteObjectVersion` is denied to everyone, and reserved prefixes are
   never served to anonymous readers.
   - a. (Recommended) Move to a `_quarantine/` prefix. Copy the version
     document, zips, and signatures there with a quarantine record, then remove
     the originals. This generalizes the `_retired/` path degraded backends
     already use, so every backend behaves the same. An S3 move is a copy plus a
     delete, so the publisher keeps `s3:DeleteObject`; on a versioned bucket
     that only writes a delete marker. `s3:DeleteObjectVersion` is denied to
     everyone, and anonymous reads are denied under reserved prefixes.
   - b. Quarantine in place, with no delete permission at all. Overwrite
     `<version>.json` with a tombstone, tag each zip as quarantined, and have
     the bucket policy deny reads of tagged objects. The absolute delete deny
     from DESIGN-0002 stands and probe scratch keys expire by lifecycle rule. It
     depends on object tagging in policy conditions, which is AWS-only, so
     Garage would keep the `_retired/` path and the two backends would differ.
   - c. Record only. Keep today's behavior (zips stay where they are) and add a
     quarantine record so `sluice` can report it. Nothing moves, but a yanked
     zip stays downloadable by anyone who knows its URL.
   - Other:

2. **Where does the example live?**

   **Resolved (2026-12-08): (a).** `examples/terraform/mirror-bucket/`.
   - a. (Recommended) `examples/terraform/mirror-bucket/`. It reads as "copy
     this", and `.docz.yaml` already excludes `examples` from the wiki.
   - b. `terraform/modules/mirror-bucket/`, consumable directly as a pinned git
     module source, which makes it a supported module tied to `sluice` release
     tags.
   - c. A separate repository.
   - Other:

3. **How much of DESIGN-0002's interface goes in the minimal example?**

   **Resolved (2026-12-08): (a).** Core posture only; the optional features are
   README recipes.
   - a. (Recommended) Core posture only: versioning, SSE-S3, public access
     block, the policy statements, `mirror_url`. Object Lock, noncurrent-version
     IA transition, and access logging become short README recipes.
   - b. The full DESIGN-0002 variable surface, each optional feature behind its
     variable.
   - c. Core posture plus access logging, since read-side forensics was a
     resolved design decision.
   - Other:

4. **How should the example help with the publisher role, given that it creates
   no IAM?**

   **Resolved (2026-12-08): (a), plus an example of the OIDC trust.** The bucket
   example outputs the policy documents and creates no IAM. A separate small
   example, `examples/terraform/publisher-role-github-oidc/`, shows the role
   with a GitHub OIDC trust for users who want it created.
   - a. (Recommended) Output a least-privilege `publisher_policy_json` and a
     read-only `planner_policy_json` scoped to this bucket, plus a README
     snippet for the GitHub OIDC trust policy. The user attaches them to a role
     they own.
   - b. Add an optional `create_publisher_role` with the OIDC trust built in.
   - c. Documentation only: list the actions in the requirements doc.
   - Other:

5. **How deep should the example's tests go?**

   **Resolved (2026-12-08): (a).** `fmt`, `validate`, and native
   `terraform test` with a mocked provider.
   - a. (Recommended) `fmt` + `validate` + native `terraform test` with a mocked
     provider, asserting the rendered policy statement by statement. No
     credentials, no new Go module, runs in seconds.
   - b. A libtftest suite with a LocalStack apply, as DESIGN-0002 described.
     Closer to the shared-family pattern, but it adds a Go test module and a
     container dependency to a copy-paste example.
   - c. `fmt` + `validate` only.
   - Other:

6. **Terraform only, or Terraform and OpenTofu?**

   **Resolved (2026-12-08): (a).** Both, as a CI matrix.
   - a. (Recommended) Both, as a CI matrix. The repo already runs its e2e oracle
     against both.
   - b. Terraform only.
   - Other:

7. **Should there be a second example for S3-compatible backends (Garage)?**

   **Resolved (2026-12-08): (a).** No Garage example; the requirements doc links
   to the runbook.
   - a. (Recommended) No. The requirements doc gets a short non-AWS section that
     links to `docs/runbooks/garage-mirror-e2e.md`; Garage has no bucket policy
     or VPCE equivalent to encode.
   - b. Yes, a Garage example alongside the AWS one.
   - Other:

8. **What happens to the shared-family module DESIGN-0002 originally
   described?**

   **Resolved (2026-12-08): (a).** Deferred to the shared family's own plan if
   it is ever wanted.
   - a. (Recommended) Deferred. This example is the reference; if the shared
     family wants a `mirror-bucket` wrapper it gets its own IMPL there, checked
     against the requirements doc here.
   - b. Still planned, in parallel with this example.
   - c. Dropped.
   - Other:

<!--docz:references:start-->

## References

- [DESIGN-0002](../design/0002-provider-mirror-bucket-terraform-module.md)
  Provider Mirror Bucket Terraform Module (this plan's design)
- [DESIGN-0001](../design/0001-sluice-provider-mirror-cli.md) sluice Provider
  Mirror CLI (`Bucket` contract, yank semantics)
- [DESIGN-0005](../design/0005-s3-compatible-storage-backends.md) S3-Compatible
  Storage Backends (probe, degraded mode)
- [IMPL-0002](0002-s3-compatible-storage-backends.md) S3-Compatible Storage
  Backends
- [IMPL-0004](0004-provider-mirror-ci-pipelines.md) Provider Mirror CI Pipelines
  (publisher role consumers, `_meta/`)
- [RFC-0001](../rfc/0001-terraform-provider-cache-and-internal-provider-mirror.md)
  Terraform Provider Cache and Internal Provider Mirror
- [Working spec](../sluice-spec.md) (HCL schema, commands, exit codes)
- [Program roadmap](../roadmap.md) (workstream 2)
- [Garage mirror e2e runbook](../runbooks/garage-mirror-e2e.md)

<!--docz:references:end-->
