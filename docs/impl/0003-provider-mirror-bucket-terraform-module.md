---
id: IMPL-0003
title: "Provider Mirror Bucket Terraform Module"
status: Draft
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
  - [Phase 2: The example module](#phase-2-the-example-module)
    - [Tasks](#tasks-1)
    - [Success Criteria](#success-criteria-1)
  - [Phase 3: Tests and CI wiring](#phase-3-tests-and-ci-wiring)
    - [Tasks](#tasks-2)
    - [Success Criteria](#success-criteria-2)
  - [Phase 4: Live verification and handoff](#phase-4-live-verification-and-handoff)
    - [Tasks](#tasks-3)
    - [Success Criteria](#success-criteria-3)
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

- [ ] Inventory the storage surface from code: the `Bucket` interface
      (`internal/publish/bucket.go`) and its S3 adapter (`cmd/sluice/bucket.go`)
      — `GetObject`, `PutObject` with `If-Match` / `If-None-Match`,
      `DeleteObject`, and list. Record the exact IAM action for each call.
- [ ] Inventory reserved prefixes and who writes them: `_sluice/probe/`
      (capability probe, on every `apply` and `plan --verbose`), `_retired/`
      (degraded backends only), and `_meta/` (run-level attestations,
      IMPL-0004).
- [ ] Write `docs/mirror-bucket-requirements.md` with three role profiles:
      publisher (`apply`), planner (`plan` and the drift backstop, read-only),
      and reader (anonymous Terraform installs). Include the bucket features
      each mode needs: versioning for full mode, honored write preconditions,
      SSE-S3 (anonymous reads cannot decrypt SSE-KMS), HTTPS only.
- [ ] Document the serving contract: REST endpoint with a trailing slash, the
      `provider_installation { network_mirror { url = ... } }` block, and the
      matching `mirror` block in the manifest.
- [ ] Resolve the delete conflict (Open Question 1): `retract`
      (`internal/publish/apply.go`) deletes `<version>.json` on yank and the
      probe deletes its scratch key, while DESIGN-0002's `DenyObjectDeletion`
      denies `s3:DeleteObject` to every principal.
- [ ] Amend DESIGN-0002: new home and shape, the corrected delete statement, and
      the wrapper-shape open question closed as superseded.
- [ ] Correct `docs/sluice-spec.md` "AWS auth" (currently "Put/Get/List, no
      delete") to match the resolved permission set.
- [ ] Update the workstream 2 row and deliverables map in `docs/roadmap.md`.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- Every S3 call in `cmd/sluice/bucket.go` maps to an IAM action listed in the
  requirements doc, and no listed action is unused by the code.
- DESIGN-0002, the spec, and the requirements doc give the same answer on
  whether the publisher may delete.
- Open Questions 1–4 and 8 are answered.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->

### Phase 2: The example module

The smallest configuration that produces a serving-ready bucket with the
DESIGN-0002 posture.

<!--docz:tasks:start-->

#### Tasks

- [ ] Create `examples/terraform/mirror-bucket/` with `versions.tf` (minimum
      Terraform/OpenTofu and `hashicorp/aws` constraints), `main.tf`,
      `policy.tf`, `variables.tf`, and `outputs.tf`.
- [ ] `main.tf`: `aws_s3_bucket`, `aws_s3_bucket_versioning` (enabled), SSE-S3
      encryption configuration, `aws_s3_bucket_public_access_block` with all
      four settings true, and bucket-owner-enforced ownership controls.
- [ ] `policy.tf`: build the policy with `jsonencode` and construct ARNs from
      `var.bucket_name`, so the rendered JSON is known at plan time and testable
      without credentials.
- [ ] Statement `AllowMirrorReadFromVPCE`: `Principal: "*"`, `s3:GetObject`,
      condition `aws:sourceVpce` in `var.vpc_endpoint_ids`.
- [ ] Statement `DenyInsecureTransport`: deny all actions when
      `aws:SecureTransport` is false.
- [ ] Delete-protection statements as resolved in Open Question 1, including the
      break-glass rendering rule from DESIGN-0002 (unconditional deny when the
      exception list is empty, since an empty `NotIn` is invalid IAM).
- [ ] Statement `DenyPolicyMutation`: deny `s3:PutBucketPolicy` and
      `s3:DeleteBucketPolicy` outside `var.policy_admin_principal_arns`; default
      on, switchable.
- [ ] Variables with validation: `bucket_name`, `vpc_endpoint_ids` (non-empty,
      `vpce-` prefixed), the principal ARN lists, `tags`. Scope the rest per
      Open Question 3.
- [ ] Outputs: `bucket_id`, `bucket_arn`, `mirror_url` (trailing slash), and the
      publisher policy output per Open Question 4.
- [ ] `README.md`: what it creates, what it deliberately does not, a copy-paste
      module call, the `.terraformrc` snippet, the manifest `mirror` block, and
      extension recipes for anything left out of the minimal surface (Object
      Lock, noncurrent-version transition, access logging, cross-account
      publisher).
- [ ] SPDX headers on the `.tf` files if the license check covers them.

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

### Phase 3: Tests and CI wiring

Prove the posture on every PR without an AWS account.

<!--docz:tasks:start-->

#### Tasks

- [ ] Pin `terraform` and `opentofu` in `mise.toml` with Renovate annotations
      (the e2e script currently runs them in containers only).
- [ ] Add `just` targets: `tf-fmt` (check), `tf-validate`, `tf-test`; fold them
      into `just lint` and `just ci` so local and CI stay identical.
- [ ] Write plan-level tests per Open Question 5: decode the rendered policy and
      assert statement by statement, never by string match.
- [ ] Cover the conditional renders: break-glass list empty vs populated,
      `DenyPolicyMutation` on vs off, and variable-validation failures.
- [ ] Assert `mirror_url` format (HTTPS, regional REST endpoint, trailing slash)
      and the non-policy posture: versioning enabled, SSE-S3, public access
      block all true.
- [ ] Run the suite under both Terraform and OpenTofu (Open Question 6).
- [ ] Add the CI job to `ci.yml`; confirm the license and secret scanners accept
      the new tree.
- [ ] Optional LocalStack leg: create the e2e bucket from the example instead of
      the script's ad-hoc create, to prove `sluice apply` plus a real `init`
      against a bucket the example produced. LocalStack does not enforce bucket
      policy, so this proves shape, not access control.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- `just ci` is green locally and in CI with the new targets included.
- Removing or weakening any policy statement fails a test.
- No test needs AWS credentials.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->

### Phase 4: Live verification and handoff

Policy evaluation is the one thing LocalStack cannot prove. This phase needs a
real AWS account and is `deferred - human required`.

<!--docz:tasks:start-->

#### Tasks

- [ ] Apply the example in a sandbox account with a real VPC endpoint.
- [ ] Reader checks: anonymous `GET` of `index.json` succeeds through the VPCE,
      fails off-VPCE, and fails over plain HTTP.
- [ ] Publisher checks with the documented policy attached to a role:
      `sluice plan`, `apply` (add), and `apply` (yank) all succeed, and the
      probe reports full mode.
- [ ] Integrity checks: deleting an object version is denied to the publisher; a
      yanked `<version>.json` is still recoverable as a noncurrent version;
      `PutBucketPolicy` is denied outside the admin list.
- [ ] Run the e2e init oracle against the real bucket: an `init` whose only
      provider source is `mirror_url`.
- [ ] Record results in the requirements doc; flip DESIGN-0002 to Implemented
      and this plan to Completed; `docz update`.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- Every reader, publisher, and integrity check above has a recorded result.
- A full add-then-yank cycle completes against a bucket built from the
  unmodified example.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:file-changes:start-->

## File Changes

| File                                           | Action | Description                                        |
| ---------------------------------------------- | ------ | -------------------------------------------------- |
| `docs/mirror-bucket-requirements.md`           | Create | Bucket contract: features, IAM per role, prefixes  |
| `examples/terraform/mirror-bucket/*.tf`        | Create | The example: bucket, posture, policy, outputs      |
| `examples/terraform/mirror-bucket/README.md`   | Create | Usage, copy-paste snippets, extension recipes      |
| `examples/terraform/mirror-bucket/tests/`      | Create | Plan-level assertions on the rendered policy       |
| `justfile`                                     | Modify | `tf-fmt`, `tf-validate`, `tf-test`; wire into `ci` |
| `mise.toml`                                    | Modify | Pin `terraform` and `opentofu`                     |
| `.github/workflows/ci.yml`                     | Modify | Terraform example job                              |
| `docs/design/0002-provider-mirror-bucket-*.md` | Modify | New home, corrected delete statement               |
| `docs/sluice-spec.md`                          | Modify | Publisher permission set                           |
| `docs/roadmap.md`                              | Modify | Workstream 2 row and deliverables map              |
| `scripts/e2e.sh`                               | Modify | Optional: bucket from the example                  |

<!--docz:file-changes:end-->

<!--docz:testing:start-->

## Testing Plan

- [ ] `fmt -check` and `validate` on the example, under Terraform and OpenTofu.
- [ ] Plan-level tests asserting each policy statement, both break-glass
      renders, and the `DenyPolicyMutation` toggle.
- [ ] Variable validation tests (empty `vpc_endpoint_ids`, malformed IDs).
- [ ] Requirements doc cross-checked against the S3 calls in
      `cmd/sluice/bucket.go`.
- [ ] `just ci` green with the new targets.
- [ ] Live policy-evaluation checks in a sandbox account (Phase 4, deferred).

<!--docz:testing:end-->

<!--docz:dependencies:start-->

## Dependencies

- Answers to the open questions below; Phase 2 cannot start before 1–4.
- IMPL-0004 for the `_meta/` prefix: if run-level attestations are written
  there, the publisher policy must allow it.
- A sandbox AWS account with a VPC endpoint, for Phase 4 only.
- `mock_provider` support in the pinned Terraform and OpenTofu versions, if Open
  Question 5 lands on (a). Confirm at the start of Phase 3.

<!--docz:dependencies:end-->

## Open Questions

1. **The design denies every delete, but `sluice` deletes on yank and in the
   probe. How should the example's delete protection work?**
   - a. (Recommended) Split the statement. Deny `s3:DeleteObjectVersion` to
     everyone except `break_glass_principal_arns` (default empty, so absolute).
     Deny `s3:DeleteObject` to everyone except a new `publisher_principal_arns`
     list. On a versioned bucket the publisher's delete only writes a delete
     marker, so every yanked byte stays recoverable and no code changes.
   - b. Keep the absolute deny and change `sluice`: stop deleting
     `<version>.json` on AWS, teach the reader to tolerate version documents
     missing from the index, and expire probe scratch keys by lifecycle rule.
   - c. Drop delete protection from the minimal example and document it as a
     hardening recipe.
   - Other:

2. **Where does the example live?**
   - a. (Recommended) `examples/terraform/mirror-bucket/`. It reads as "copy
     this", and `.docz.yaml` already excludes `examples` from the wiki.
   - b. `terraform/modules/mirror-bucket/`, consumable directly as a pinned git
     module source, which makes it a supported module tied to `sluice` release
     tags.
   - c. A separate repository.
   - Other:

3. **How much of DESIGN-0002's interface goes in the minimal example?**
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
   - a. (Recommended) Output a least-privilege `publisher_policy_json` and a
     read-only `planner_policy_json` scoped to this bucket, plus a README
     snippet for the GitHub OIDC trust policy. The user attaches them to a role
     they own.
   - b. Add an optional `create_publisher_role` with the OIDC trust built in.
   - c. Documentation only: list the actions in the requirements doc.
   - Other:

5. **How deep should the example's tests go?**
   - a. (Recommended) `fmt` + `validate` + native `terraform test` with a mocked
     provider, asserting the rendered policy statement by statement. No
     credentials, no new Go module, runs in seconds.
   - b. A libtftest suite with a LocalStack apply, as DESIGN-0002 described.
     Closer to the shared-family pattern, but it adds a Go test module and a
     container dependency to a copy-paste example.
   - c. `fmt` + `validate` only.
   - Other:

6. **Terraform only, or Terraform and OpenTofu?**
   - a. (Recommended) Both, as a CI matrix. The repo already runs its e2e oracle
     against both.
   - b. Terraform only.
   - Other:

7. **Should there be a second example for S3-compatible backends (Garage)?**
   - a. (Recommended) No. The requirements doc gets a short non-AWS section that
     links to `docs/runbooks/garage-mirror-e2e.md`; Garage has no bucket policy
     or VPCE equivalent to encode.
   - b. Yes, a Garage example alongside the AWS one.
   - Other:

8. **What happens to the shared-family module DESIGN-0002 originally
   described?**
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
