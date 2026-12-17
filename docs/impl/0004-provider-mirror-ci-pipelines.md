---
id: IMPL-0004
title: "Provider Mirror CI Pipelines"
status: Draft
author: Donald Gifford
created: 2026-12-08
---

<!-- markdownlint-disable-file MD024 MD025 MD041 -->

# IMPL-0004: Provider Mirror CI Pipelines

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->

- [Objective](#objective)
- [Scope](#scope)
  - [In Scope](#in-scope)
  - [Out of Scope](#out-of-scope)
- [Implementation Phases](#implementation-phases)
  - [Phase 1: CLI pipeline gap closure and the setup action](#phase-1-cli-pipeline-gap-closure-and-the-setup-action)
    - [Tasks](#tasks)
    - [Success Criteria](#success-criteria)
  - [Phase 2: Plan-comment action and the JSON contract](#phase-2-plan-comment-action-and-the-json-contract)
    - [Tasks](#tasks-1)
    - [Success Criteria](#success-criteria-1)
  - [Phase 3: Reference approved-versions pipeline](#phase-3-reference-approved-versions-pipeline)
    - [Tasks](#tasks-2)
    - [Success Criteria](#success-criteria-2)
  - [Phase 4: Renovate wiring](#phase-4-renovate-wiring)
    - [Tasks](#tasks-3)
    - [Success Criteria](#success-criteria-3)
  - [Phase 5: Integrity verifier](#phase-5-integrity-verifier)
    - [Tasks](#tasks-4)
    - [Success Criteria](#success-criteria-4)
  - [Phase 6: Rollout](#phase-6-rollout)
    - [Tasks](#tasks-5)
    - [Success Criteria](#success-criteria-5)
- [File Changes](#file-changes)
- [Testing Plan](#testing-plan)
- [Dependencies](#dependencies)
- [Open Questions](#open-questions)
- [References](#references)
  <!-- markdownlint-restore -->
  <!--toc:end-->

<!--docz:objective:start-->

## Objective

Implement DESIGN-0003: the automation that makes the mirror hands-off. That is
the remaining gaps in this repo's own pipeline, the pieces `sluice` ships for
other repos to use (install action, plan-comment action, run-level attestation),
a reference approved-versions pipeline (plan on PR, apply on merge, daily drift
backstop), the Renovate wiring in both directions, and the event-driven
integrity verifier.

The CLI pipeline in DESIGN-0003 is already mostly in place from IMPL-0001:
`ci.yml` runs lint, race tests, a LocalStack integration job, and the e2e init
oracle for Terraform and OpenTofu, and `release.yml` publishes GPG-signed
archives, checksums, and SBOMs on merge. This plan closes what is left and
builds everything downstream of a release.

**Implements:** DESIGN-0003 (program context: `docs/roadmap.md`, workstream 3;
the verifier deliverable is gated on INV-0001)

<!--docz:objective:end-->

<!--docz:scope:start-->

## Scope

<!--docz:in-scope:start-->

### In Scope

- Reconciling DESIGN-0003's CLI pipeline with what exists: the container image
  it describes versus the archives-only release this repo decided on, and the
  distribution channel.
- A `setup` composite action that installs a pinned, verified `sluice` plus a
  compatible `cosign` on a runner.
- A plan-comment composite action that renders `plan --json` as a per-provider
  add/remove/platform table, with the JSON schema published as the contract.
- Run-level apply attestation under `_meta/`: cosign evidence binding change set
  to PR to CI run.
- Reference approved-versions workflows: plan on PR, apply on merge, a single
  concurrency group, conflict handling, and the daily drift backstop.
- Renovate wiring: inflow (upstream registry to approval PRs) and outflow
  (mirror `index.json` to consumer repos).
- The integrity verifier, once INV-0001 decides its runtime shape.

<!--docz:in-scope:end-->

<!--docz:out-of-scope:start-->

### Out of Scope

- Policy enforcement pipelines and the policy bundle release (IMPL-0005).
- Atlantis-side configuration and the `.terraformrc` cutover (roadmap workstream
  5).
- Provisioning the publisher OIDC role, the VPC runners, the CloudTrail trail,
  or the EventBridge rule. These are documented inputs; the bucket-side contract
  is IMPL-0003.
- The internal tool registry itself. DESIGN-0003 defers distribution to an RFC
  that has not landed (Open Question 3).

<!--docz:out-of-scope:end-->
<!--docz:scope:end-->

## Implementation Phases

Each phase builds on the previous one. A phase is complete when all its tasks
are checked off and its success criteria are met. Phase 5 is the exception: it
is gated on INV-0001 and can run after Phase 6 has started.

---

<!--docz:phase:start-->

### Phase 1: CLI pipeline gap closure and the setup action

Make a released `sluice` trivially and verifiably installable in someone else's
workflow. Everything later depends on this.

**Pipeline audit (2026-12-15).** DESIGN-0003's "CLI repository pipeline", line
by line, against `ci.yml`, `release.yml`, and `.goreleaser.yml`:

| DESIGN-0003 line                                   | Status  | What exists                                                                                                                              |
| -------------------------------------------------- | ------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| PR/main: `go test ./...` with `-race`              | Done    | `ci.yml` job `test-go`: `just test-coverage` (race) plus the per-package coverage gate.                                                  |
| PR/main: LocalStack service for integration tests  | Done    | `ci.yml` job `integration`: LocalStack 4.4 service, `just test-integration`.                                                             |
| PR/main: lint per the Go standards                 | Done    | `ci.yml` job `lint` (golangci-lint v2.11.4); `terraform-examples` adds fmt and validate for the examples.                                |
| PR/main: e2e, apply to LocalStack then `init`      | Done    | `ci.yml` job `e2e`, Terraform and OpenTofu, including a yank leg; the bucket comes from the mirror-bucket example.                       |
| Release (tag): goreleaser builds platform binaries | Changed | Releases run on merge to `main`: `pr-semver-bump` tags from the PR label, then goreleaser builds linux and darwin on amd64 and arm64.    |
| Release: archives, checksums, signatures           | Changed | `.tar.gz` archives, `checksums.txt` GPG-signed as `checksums.txt.sig`, and a syft SPDX SBOM per archive. Not in the design; added.       |
| Release: a container image                         | Dropped | Archives only (Open Question 2). Workflows install through the setup action, which pins a version and verifies it.                       |
| Release: image pinned by digest in workflows       | Dropped | Replaced by the setup action's pinned `version` input and checksum and signature verification.                                           |
| Distribution: the internal tool registry channel   | Changed | GitHub Releases is the documented channel (setup action in CI, mise `github:` on machines); also in our internal registry, unpublicized. |

<!--docz:tasks:start-->

#### Tasks

- [x] Audit `ci.yml` and `release.yml` against DESIGN-0003's "CLI repository
      pipeline" and record each line as done, changed, or dropped.
- [x] Amend DESIGN-0003: releases are archives only, with no container image.
- [x] Document GitHub Releases as the public install path in the README: the
      setup action in CI and mise's `github:` backend on developer machines.
- [ ] Add `sluice` to our internal tool registry as well. This is for our own
      use only: the repo is public, so the public docs do not point at it.
      `deferred - human required`: the entry lands in another repository
      (`donaldgifford/Aqua-Registry`, private, or
      `donaldgifford/forge-registry`, public), not this branch. The package is
      the GitHub release: archives `sluice_{{version}}_{{os}}_{{arch}}.tar.gz`,
      `checksums.txt`, and `checksums.txt.sig` from
      `actions/setup/release-signing-key.asc`. The registry's dry run found the
      GPG signature is not natively verifiable by aqua (checksum-only), so
      releases now also carry GitHub build provenance
      (`actions/attest-build-provenance` in `release.yml`); submit the entry
      once a release with attestations is out.
- [x] Create `actions/setup/action.yml`: inputs `version` (required, no
      `latest`) and `cosign-version`; download the release archive for the
      runner's OS/arch, verify it against the release checksums and the checksum
      file's GPG signature, add it to `PATH`.
- [x] Have the setup action ensure `cosign` at or above the version `apply`
      preflights (2.4), failing early with a clear message otherwise.
- [x] Add a CI job that exercises the setup action against the latest published
      release on Linux and macOS runners, amd64 and arm64 where available.
- [x] Document the manual equivalent (download, verify, install) for non-Actions
      CI.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- A workflow in another repo can `uses:` the setup action at a pinned ref and
  run `sluice validate` with no other install steps.
- A tampered archive or checksum file fails the action before the binary runs.
- DESIGN-0003 no longer describes an artifact this repo does not publish.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->

### Phase 2: Plan-comment action and the JSON contract

Turn `plan --json` into the reviewer-facing diff, and pin the JSON so bots can
rely on it.

<!--docz:tasks:start-->

#### Tasks

- [x] Publish the `plan --json` schema as `docs/schemas/plan.schema.json` (the
      `add` / `remove` / `add_platform` shape in `docs/sluice-spec.md`) and add
      a test that validates real plan output against it.
- [x] Implement the Markdown renderer per Open Question 4: one table per
      provider, add / remove (yank) / platform-add rows, a summary line matching
      the human plan output, and a distinct "no changes" body.
- [x] Golden-file tests for the renderer: empty plan, adds only, yank only,
      platform add, multiple registries, and a large plan that must truncate
      below GitHub's comment size limit.
- [x] Create `actions/plan-comment/action.yml`: run `validate`, then
      `plan --json --detailed-exitcode`; treat exit 2 as "changes present" and
      exit 1 as a failed check.
- [x] Post a sticky comment: find the previous one by a hidden marker and update
      it in place, so a PR carries one current plan, not a history.
- [x] Emit outputs for callers: `exitcode`, `has-changes`, and the path to the
      plan JSON.
- [x] Support fork PRs safely: the action needs only read access to the bucket
      and `pull-requests: write`; document the permissions block.
- [x] Add a standalone mode with no PR comment (job summary only), so module
      repos can use it as a check per DESIGN-0003 Open Question 1.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- A PR that adds one version and yanks another shows exactly one comment with
  both rows, updated in place on the next push. (The `plan-comment` CI job seeds
  exactly that plan against LocalStack and asserts one fixture comment on every
  PR push.)
- A plan with no changes produces a passing check and a "no changes" comment.
  (Exit 0 passes the step; the `empty` golden file pins the body.)
- A schema-breaking change to the plan JSON fails a test in this repo.
  (`TestPlanJSONMatchesSchema` and `TestPlanSchemaRejectsDrift`.)

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->

### Phase 3: Reference approved-versions pipeline

The plan/apply/backstop workflows, proven end to end in this repo's CI against
LocalStack before any real bucket sees them.

<!--docz:tasks:start-->

#### Tasks

- [x] Create `examples/governance/` as the home for the reference pipeline: the
      governance repo is made by copying it.
- [x] Manifest skeleton: a `mirror` block plus a permanent canary provider
      (`hashicorp/null`), so every apply and every drift plan verifies one real
      provider end to end.
- [x] Plan-on-PR workflow: setup action, plan-comment action, read-only
      credentials, `runs-on` as an input defaulting to the self-hosted VPC
      runner label.
- [x] Apply-on-merge workflow: `apply --auto-approve` under the publisher
      identity, wrapped in a GitHub environment with reviewers disabled and
      deployment logging on.
- [x] Document the publisher OIDC trust condition
      (`repo:<org>/<repo>:ref:refs/heads/main`) and the role policy, linking to
      the requirements contract from IMPL-0003.
- [x] One `concurrency` group shared by plan-on-main, apply, and the backstop,
      with `cancel-in-progress: false`, so runs queue and nothing is cancelled.
- [x] Conflict handling: on exit 3, re-run `plan`, attach the fresh diff to the
      job summary, and fail the job for a human.
- [x] Registry-outage handling: bounded retry with backoff around `apply`, then
      fail; confirm a failed apply leaves the index untouched.
- [x] Run-level attestation per Open Question 5: cosign over the applied change
      set plus outcome, stored under `_meta/`, keyed so one run maps to one
      evidence object. Note that `apply --json` prints the plan today and does
      not carry an outcome. Done as `apply --attest-run`: a record and its
      Sigstore bundle at `_meta/runs/<run-id>.json[.sigstore.json]`. Finding
      along the way: the per-artifact `.intoto.jsonl` files `apply` uploads are
      cosign's `--output-attestation`, the unsigned in-toto statement, not a
      signed envelope; Phase 5's artifact check needs a signed form.
- [x] Daily drift backstop: scheduled `plan --detailed-exitcode`; on exit 2 open
      or update a single drift issue and alert per Open Question 9; on exit 0
      close the issue.
- [x] Backend profiles per Open Question 6: endpoint, path style, and credential
      source as inputs.
- [x] CI in this repo that runs the plan, apply, attest, and backstop steps
      against LocalStack, as DESIGN-0003's testing strategy calls for.
- [x] A drift test: mutate the LocalStack bucket out of band and assert the
      backstop reports exit 2 and renders the drift.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- From a clean LocalStack bucket, CI plans, applies, attests, and re-plans to an
  empty diff using the reference workflows' own steps. (`just governance-e2e`,
  CI job `governance`.)
- Two applies started together queue; neither is cancelled and the second sees
  the first's result. (The harness serializes two concurrent applies with a lock
  standing in for the `sluice-mirror` concurrency group: both succeed and the
  second records `no_changes`. It also checks both workflows declare the group
  with `cancel-in-progress: false`; GitHub's own queueing is not exercised
  outside a real repository.)
- An out-of-band bucket write turns the backstop red with a readable diff.
  (Harness step 8: exit 2 and a `remove (yank)` row for the injected version.)
- Every apply leaves one verifiable attestation under `_meta/`. (Every
  `sluice-apply.sh` try writes one; the harness verifies the first with
  `cosign verify-blob-attestation` and checks the outcomes of the rest.)

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->

### Phase 4: Renovate wiring

Automate both directions of the version flow so humans only review PRs.

<!--docz:tasks:start-->

#### Tasks

- [x] Inflow: a custom regex manager over the manifest's `versions = [...]`
      lists using the `terraform-provider` datasource, deriving the provider
      address from the block label.
- [x] Handle non-default registries (for example `registry.opentofu.org`
      addresses) with the right `registryUrl`.
- [x] Decide how a new upstream version is proposed: appended to the list, never
      replacing an entry, since the list is an allowlist and not a pin.
- [x] Outflow: a `customDatasource` per mirror pointed at each provider's
      `index.json`, with a jsonata transform turning the keys of `.versions`
      into releases.
- [x] Outflow package rule that redirects `terraform-provider` lookups in
      consumer repos to the mirror datasource, so PRs can only reference
      mirrored versions.
- [x] Publish the inflow and outflow presets in `donaldgifford/renovate-config`.
      (`:sluice-inflow` and `:sluice-outflow(<mirror-url>)`, renovate-config
      #19.)
- [x] Add a standard, self-contained Renovate example under
      `examples/governance/renovate/`, based on our config but with no
      dependency on the org presets, so other users can copy it as is.
- [x] Fixture tests: a sample manifest and a canned `index.json`, validated with
      `renovate-config-validator` and a local dry run.
      (`just     renovate-fixtures`, in the official Renovate image.)
- [x] Document reachability: the outflow datasource needs to read the mirror, so
      hosted Renovate cannot reach a VPC-only bucket.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- A dry run against the fixture manifest proposes an upstream version that is
  not yet listed, as an addition. (Script step 2: every block gets an update
  whose replace target is the list's last entry and closing bracket.)
- A dry run against a consumer fixture proposes only versions present in the
  fixture `index.json`. (Step 3: 3.2.3, while upstream offers newer.)
- A version yanked from the fixture index stops being proposed. (Step 4.)

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->

### Phase 5: Integrity verifier

The edge-triggered check behind the level-triggered backstop. Gated on INV-0001,
whose Findings, Conclusion, and Recommendation are still empty.

**Deferred - human required (2026-12-15):** every task below waits on INV-0001,
a decision for the maintainer. The current leaning is to ship both shapes as
options (an EventBridge-triggered Lambda and an SQS-fed sidecar) over one shared
verification core, so the INV may conclude "both" rather than pick one.

<!--docz:tasks:start-->

#### Tasks

- [ ] Run and conclude INV-0001 (Lambda versus queue-fed sidecar, then code
      home); record the decision in `docs/roadmap.md` and amend DESIGN-0003.
- [ ] Add the verifier as a second binary (INV-0001's hypothesis:
      `cmd/sluice-verifier` here, reusing `internal/mirror` types and the cosign
      path in `internal/publish`); adjust if the INV concludes otherwise.
- [ ] Event intake: parse CloudTrail S3 write data events delivered through
      EventBridge, in the envelope the chosen shape receives.
- [ ] Principal check: the writer must be the configured publisher role; any
      other principal is a finding.
- [ ] Artifact check: a zip must have a valid cosign signature and attestation
      within a configurable grace window, since signatures land after zips.
- [ ] Ignore or separately classify writes under reserved prefixes
      (`_sluice/probe/`, `_meta/`, `_retired/`).
- [ ] Findings sink: open an incident issue and alert per Open Question 9; make
      repeated findings for one object idempotent.
- [ ] Failure semantics: retry, dead-letter, and the documented gap the daily
      backstop covers while the verifier is down.
- [ ] Unit tests with recorded event fixtures; an integration test that feeds a
      synthetic event for a LocalStack object.
- [ ] Packaging in `.goreleaser.yml` per the INV outcome, and an example of the
      event wiring (rule, target, permissions) for operators to copy.
- [ ] Game-day procedure as a runbook: an out-of-band write pages within
      seconds; then repeat with the event rule disabled to prove the backstop.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- INV-0001 is Concluded and DESIGN-0003 reflects its outcome.
- A synthetic write by a non-publisher principal produces exactly one finding.
- A publisher write of a zip whose signature arrives inside the grace window
  produces none; one whose signature never arrives produces one.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->

### Phase 6: Rollout

DESIGN-0003's migration plan against a real bucket. These tasks need real
infrastructure and are `deferred - human required`.

**Deferred - human required:** all tasks in this phase.

<!--docz:tasks:start-->

#### Tasks

- [ ] Create the governance repo from the reference pipeline (Open Question 8)
      with CODEOWNERS routing manifest changes to the approving group.
- [ ] Plan-only first: PR checks on, apply off; seed the manifest with
      `sluice bootstrap` and review the result.
- [ ] Enable apply-on-merge and run one supervised merge, checking the audit log
      lines and the `_meta/` attestation by hand.
- [ ] Enable the daily backstop and Renovate inflow.
- [ ] Deploy the verifier (after Phase 5) and run the game-day.
- [ ] Roll out the outflow datasource with the org-wide cutover (roadmap
      workstream 5).
- [ ] Flip DESIGN-0003 to Implemented and this plan to Completed; `docz update`.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- A version-add PR goes from Renovate proposal to served-from-mirror with no
  manual step besides review and merge.
- Seven consecutive daily backstop runs report an empty plan.
- The game-day pages on both the event path and the backstop path.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:file-changes:start-->

## File Changes

| File                                        | Action | Description                                       |
| ------------------------------------------- | ------ | ------------------------------------------------- |
| `actions/setup/action.yml`                  | Create | Install and verify a pinned `sluice` and `cosign` |
| `actions/plan-comment/action.yml`           | Create | Plan, render, sticky PR comment                   |
| `docs/schemas/plan.schema.json`             | Create | The `plan --json` contract                        |
| `cmd/sluice/` + `internal/` (renderer)      | Modify | Markdown plan renderer per Open Question 4        |
| `cmd/sluice/apply*.go`, `internal/publish/` | Modify | Run-level attestation per Open Question 5         |
| `examples/governance/`                      | Create | Manifest skeleton and reference workflows         |
| `examples/governance/renovate/`             | Create | Standalone Renovate example and fixtures          |
| `cmd/sluice-verifier/` (per INV-0001)       | Create | Integrity verifier                                |
| `.github/workflows/ci.yml`                  | Modify | Action tests and reference-pipeline job           |
| `.goreleaser.yml`                           | Modify | Verifier packaging                                |
| `docs/design/0003-provider-mirror-ci-*.md`  | Modify | Image, distribution, verifier shape               |
| `docs/investigation/0001-verifier-*.md`     | Modify | Findings, conclusion, recommendation              |
| `docs/sluice-spec.md`                       | Modify | New flags or subcommands, `_meta/` layout         |
| `docs/runbooks/`                            | Create | Game-day and drift-response procedures            |

<!--docz:file-changes:end-->

<!--docz:testing:start-->

## Testing Plan

- [x] Setup action exercised in CI against a real release, including a
      tampered-artifact negative test.
- [x] Plan JSON validated against the published schema.
- [x] Golden-file tests for the Markdown renderer.
- [x] Reference pipeline run end to end against LocalStack in CI, including the
      concurrency and out-of-band drift cases.
- [x] Attestation round trip: every CI apply's `_meta/` object verifies with
      `cosign`.
- [x] Renovate fixture dry runs for inflow and outflow
      (`just renovate-fixtures`).
- [ ] Verifier unit and integration tests with recorded events (Phase 5).
- [x] `just ci` green; coverage floor holds for any new `internal/` package.
- [ ] Game-day against real infrastructure (Phase 6, deferred).

<!--docz:testing:end-->

<!--docz:dependencies:start-->

## Dependencies

- INV-0001 for Phase 5 only. Nothing else waits on it.
- IMPL-0003 for the publisher and planner permission sets and for write access
  to `_meta/`.
- Self-hosted runners that can reach the bucket, for any real (non-LocalStack)
  run.
- A publisher identity: an OIDC role on AWS, or static keys on S3-compatible
  backends, which have no OIDC equivalent (DESIGN-0005).
- CloudTrail write data events and an EventBridge rule for the verifier. These
  exist only on AWS.
- A governance repo for Phase 6.

<!--docz:dependencies:end-->

## Open Questions

1. **Where do the approved-versions workflows live, and how does the governance
   repo consume them?**

   **Resolved (2026-12-08): (a).** Templates under `examples/governance/`,
   exercised by this repo's CI.
   - a. (Recommended) As templates under `examples/governance/` in this repo
     (manifest skeleton, workflows, Renovate config), exercised by this repo's
     CI. The governance repo is created by copying them. This matches the
     copy-and-adapt direction for workstream 2.
   - b. As reusable workflows (`workflow_call`) in this repo that the governance
     repo calls at a pinned ref. One source of truth and upgrades by bumping the
     ref, at the cost of coupling every run to this repo.
   - c. Written directly in the governance repo, with this plan split and the
     pipeline tasks tracked there.
   - Other:

2. **DESIGN-0003 says the release builds a container image; this repo ships
   archives only. Which stands?**

   **Resolved (2026-12-08): (a).** Archives only; DESIGN-0003 is amended.
   - a. (Recommended) Archives only. Workflows install through the setup action,
     which pins a version and verifies checksums and signature; amend
     DESIGN-0003.
   - b. Add an image to the release and pin it by digest in workflows, as the
     design says.
   - Other:

3. **What is the distribution channel, given the internal tool registry RFC has
   not landed?**

   **Resolved (2026-12-08): (a), plus our own registry.** GitHub Releases is the
   documented channel. `sluice` is also added to our internal tool registry, but
   that is not presented to other users because this repo is public.
   - a. (Recommended) GitHub Releases: the setup action in CI and mise's
     `github:` backend on developer machines. Revisit when the registry RFC
     lands.
   - b. Block distribution work on the registry RFC.
   - c. Add an aqua registry entry now.
   - Other:

4. **Where does the Markdown plan renderer live?**

   **Resolved (2026-12-08): (a).** A `sluice` subcommand that reads plan JSON
   and writes Markdown.
   - a. (Recommended) A `sluice` subcommand that reads plan JSON and writes
     Markdown. The JSON contract is what gets exercised, the renderer is
     golden-tested in Go, and the action stays a thin wrapper.
   - b. A `--markdown` output mode on `plan`, next to the human and JSON
     renderers. Simpler to call, but it bypasses the JSON contract.
   - c. `jq` and shell inside the composite action, with no CLI change.
   - Other:

5. **How is the run-level apply attestation produced?**

   **Resolved (2026-12-08): (a).** Natively in `sluice apply`, behind a flag.
   - a. (Recommended) Natively in `sluice apply`, behind a flag. The CLI already
     holds the cosign path and the bucket client, so it works unchanged on
     custom endpoints and can record the real outcome. This departs from the
     design's wording that "the workflow then attests".
   - b. A composite action wrapping `cosign attest-blob` and an upload step, as
     the design describes. No CLI change, but it needs separate S3 tooling on
     the runner and attests what the workflow saw, not what `apply` did.
   - c. Defer until the verifier exists to consume it.
   - Other:

6. **Which backend do the reference workflows target?**

   **Resolved (2026-12-08): (a).** Backend-neutral, with AWS and Garage profiles
   documented.
   - a. (Recommended) Backend-neutral: endpoint, path style, and credential
     source are inputs. CI proves them on LocalStack; the docs carry an AWS
     profile (OIDC role, VPC runner) and a Garage profile (static keys,
     `--allow-unversioned-backend`).
   - b. AWS only, as DESIGN-0003 was written.
   - c. Garage first, AWS when a sandbox account exists.
   - Other:

7. **Where do the Renovate presets live?**

   **Resolved (2026-12-08): (a), plus a standalone example.** Presets live in
   `donaldgifford/renovate-config`. This repo also ships a standard Renovate
   example based on that config that works without the presets.
   - a. (Recommended) In `donaldgifford/renovate-config`, where the org's
     Renovate config already lives, with the fixtures and examples in this repo.
   - b. Inline in the governance template's `renovate.json` and documented for
     consumers to copy.
   - Other:

8. **Does the governance repo exist, and what is it called?** DESIGN-0003 calls
   it `approved-providers`; the roadmap resolved on one governance repo holding
   the manifest and the policy library.

   **Resolved (2026-12-08): (a).** Not yet; create
   `donaldgifford/approved-providers` at the start of Phase 6.
   - a. (Recommended) Not yet. Create `donaldgifford/approved-providers` at the
     start of Phase 6, and let IMPL-0005 decide whether the policy library joins
     it.
   - b. It exists already (name it under Other).
   - c. Use a directory in an existing infrastructure repo instead of a new
     repo.
   - Other:

9. **What do drift and verifier findings alert through?**

   **Resolved (2026-12-08): (a).** A GitHub issue as the built-in sink, plus an
   optional webhook input.
   - a. (Recommended) A GitHub issue is the only built-in sink (one drift issue,
     opened, updated, and closed by the workflow), plus an optional webhook URL
     input for paging.
   - b. A specific paging integration built in (name it under Other).
   - c. Issue only, no paging hook.
   - Other:

10. **How should Phase 5 be sequenced while INV-0001 is unanswered?**

    **Resolved (2026-12-08): (a).** The verifier is blocked on INV-0001, which
    is the first task of Phase 5.
    - a. (Recommended) Treat the verifier as blocked and run INV-0001 as the
      first task of Phase 5; Phases 1–4 and 6 proceed, with the daily backstop
      as the only detection until then.
    - b. Build the Lambda as DESIGN-0003 wrote it and skip the investigation.
    - c. Drop the event-driven verifier and rely on the backstop alone; it is
      the only option on non-AWS backends anyway.
    - Other:

<!--docz:references:start-->

## References

- [DESIGN-0003](../design/0003-provider-mirror-ci-pipelines.md) Provider Mirror
  CI Pipelines (this plan's design)
- [INV-0001](../investigation/0001-verifier-runtime-shape-and-code-home.md)
  Verifier Runtime Shape and Code Home (gates Phase 5)
- [DESIGN-0001](../design/0001-sluice-provider-mirror-cli.md) sluice Provider
  Mirror CLI (plan JSON, exit codes)
- [DESIGN-0005](../design/0005-s3-compatible-storage-backends.md) S3-Compatible
  Storage Backends (non-AWS identity and degraded mode)
- [IMPL-0001](0001-sluice-provider-mirror-cli.md) sluice Provider Mirror CLI
  (existing CI and release pipeline)
- [IMPL-0003](0003-provider-mirror-bucket-terraform-module.md) Provider Mirror
  Bucket Terraform Module (permission sets, `_meta/`)
- [IMPL-0005](0005-policy-library-generator-and-oci-distribution.md) Policy
  Library, Generator, and OCI Distribution
- [RFC-0001](../rfc/0001-terraform-provider-cache-and-internal-provider-mirror.md)
  Terraform Provider Cache and Internal Provider Mirror
- [Working spec](../sluice-spec.md) (commands, plan JSON, exit codes)
- [Program roadmap](../roadmap.md) (workstream 3)

<!--docz:references:end-->
