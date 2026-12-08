---
id: IMPL-0005
title: "Policy Library, Generator, and OCI Distribution"
status: Draft
author: Donald Gifford
created: 2026-12-08
---

<!-- markdownlint-disable-file MD024 MD025 MD041 -->

# IMPL-0005: Policy Library, Generator, and OCI Distribution

<!--toc:start-->
<!-- markdownlint-capture -->
<!-- markdownlint-disable MD013 -->

- [Objective](#objective)
- [Scope](#scope)
  - [In Scope](#in-scope)
  - [Out of Scope](#out-of-scope)
- [Implementation Phases](#implementation-phases)
  - [Phase 1: Provider-allowlist slice](#phase-1-provider-allowlist-slice)
    - [Tasks](#tasks)
    - [Success Criteria](#success-criteria)
  - [Phase 2: Generator and conventions enforcement](#phase-2-generator-and-conventions-enforcement)
    - [Tasks](#tasks-1)
    - [Success Criteria](#success-criteria-1)
  - [Phase 3: Bundle build, OCI distribution, and signing](#phase-3-bundle-build-oci-distribution-and-signing)
    - [Tasks](#tasks-2)
    - [Success Criteria](#success-criteria-2)
  - [Phase 4: Consumer integration](#phase-4-consumer-integration)
    - [Tasks](#tasks-3)
    - [Success Criteria](#success-criteria-3)
  - [Phase 5: Module-source governance, exceptions, and promotion](#phase-5-module-source-governance-exceptions-and-promotion)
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

Implement DESIGN-0004: a policy library whose rules are hand-written Rego and
whose data is generated from systems of record, a Go generator for that data and
for per-policy docs, and a release pipeline that ships the library as a signed
OCI bundle that Atlantis, repo-guardian, and CI pin and verify.

The first data source is `sluice export`, which already exists and emits the
deterministic `{"providers": {...}}` document the provider-allowlist rules
consume. That makes the provider slice the natural starting point: it is the
only part of the library whose contract this repo owns. The rest of the library
is designed to live in the governance repo, which does not exist yet (Open
Question 1).

**Implements:** DESIGN-0004 (program context: `docs/roadmap.md`, workstream 4;
governed by ADR-0001 and ADR-0002)

<!--docz:objective:end-->

<!--docz:scope:start-->

## Scope

<!--docz:in-scope:start-->

### In Scope

- The provider-allowlist policies from DESIGN-0004's worked example: lock-file,
  plan-JSON, and `required_providers` rules with stable codes PROV001–PROV003,
  tests, and fixtures.
- `data/providers.json` produced by `sluice export`, kept honest by a drift
  check in CI.
- Repository layout and conventions: one concern per file, package naming, OPA
  metadata annotations, `deny_*` / `warn_*` severity.
- The generator: data documents from `defs/` HCL, per-policy docs and the README
  index from annotations, and `generate --check`. It never emits Rego.
- Bundle build, `conftest push` to an OCI registry, cosign signing, the `stable`
  tag, and a contract test that evaluates the built bundle the way consumers
  will.
- Consumer integration assets: pull-and-verify, the Atlantis hook, a reusable CI
  workflow, and Renovate pin bumps.
- Module-source governance in `warn`, and the exceptions data wiring.

<!--docz:in-scope:end-->

<!--docz:out-of-scope:start-->

### Out of Scope

- A policy decision service. Evaluation is always local through Conftest/OPA.
- Kubernetes admission policies; the layout leaves room for them.
- The exceptions service itself. This plan consumes its export, or an interim
  stand-in (Open Question 4).
- The Atlantis deployment change that switches the policy stage to the bundle,
  and the repo-guardian code change that embeds pull-and-verify. Both are
  coordination points owned elsewhere (Open Questions 6 and 7).
- A violation dashboard (Open Question 9).

<!--docz:out-of-scope:end-->
<!--docz:scope:end-->

## Implementation Phases

Each phase builds on the previous one. A phase is complete when all its tasks
are checked off and its success criteria are met.

---

<!--docz:phase:start-->

### Phase 1: Provider-allowlist slice

Three rules, one data document, and the tests around them. Proves the
conventions on the smallest real policy set and pins the `sluice export`
contract from the consuming side.

<!--docz:tasks:start-->

#### Tasks

- [ ] Create the slice under `examples/policy/` in this repo, with the layout:
      `policy/provider/`, `data/`, and fixture directories.
- [ ] Pin `conftest` and `opa` in `mise.toml` with Renovate annotations.
- [ ] Confirm the parsed input shapes with `conftest parse` before writing any
      rule, as DESIGN-0004 requires: `.terraform.lock.hcl`,
      `terraform show     -json` output, and `*.tf` with `required_providers`.
      Record the shapes as fixtures.
- [ ] Write `policy/provider/allowlist.rego` (lock file): PROV001 unknown
      provider, PROV002 unapproved version, PROV003 missing `h1:` hash.
- [ ] Write `policy/provider/allowlist_plan.rego` (plan JSON): PROV001 over
      `configuration.provider_config`.
- [ ] Write `policy/provider/allowlist_src.rego` (`required_providers`): PROV001
      with source canonicalization for two-part and three-part addresses.
- [ ] Add OPA metadata annotations to every rule: title, description, severity,
      remediation URL.
- [ ] `*_test.rego` for every rule, including expected-pass cases: an approved
      provider and version, an OpenTofu registry address, and a provider nested
      in a child module.
- [ ] Generate `data/providers.json` with `sluice export` from a fixture
      manifest, and add a check that fails when the committed file differs from
      fresh output.
- [ ] Add a contract test in this repo that the `export` output satisfies what
      the rules read: top-level `providers`, full source addresses as keys,
      version arrays as values.
- [ ] `just` targets for `opa test`, the coverage check (Open Question 5),
      `opa fmt` and Rego lint, and the export drift check; wire them into CI.
- [ ] Document the invocation for each enforcement point: Atlantis policy stage,
      module-repo CI, and a local pre-commit run.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- `conftest test` denies a lock file with an unlisted provider, an unapproved
  version, or no `h1:` hash, each with its stable code, and passes a compliant
  one.
- The same data document drives all three rule files.
- Changing the fixture manifest without regenerating `data/providers.json` fails
  CI.
- A change to the `export` schema that would break the rules fails a test in
  this repo.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->

### Phase 2: Generator and conventions enforcement

The Go generator that turns `defs/` into data documents and annotations into
docs, and the checks that make an undocumented or drifted policy fail
structurally.

<!--docz:tasks:start-->

#### Tasks

- [ ] Scaffold the generator as a standalone Go binary in the library's repo
      with `hclkit` for HCL decoding, as DESIGN-0004 specifies.
- [ ] Define the `defs/` HCL schema for module origins: allowed registry
      hostnames, approved git organizations, and the pin requirement.
- [ ] `generate`: render `data/module_origins.json` from `defs/` with sorted
      keys and deterministic bytes.
- [ ] Exceptions data per Open Question 4: entries with scope (repo or
      resource), code, expiry, and approval reference, rendered to
      `data/exceptions.json`.
- [ ] Docs rendering: `docs/policies/<domain>/<rule>.md` and a README index from
      the OPA metadata annotations.
- [ ] Fail generation when a rule lacks any required annotation, so an
      undocumented rule cannot merge.
- [ ] Enforce the conventions mechanically: package name matches
      `policy.<domain>.<name>`, rule names start with `deny_` or `warn_`, every
      message starts with a registered code, and no code is reused.
- [ ] `generate --check`: exit non-zero when committed generated files differ
      from fresh output; add it to CI.
- [ ] Mark generated files as generated (header comment and `.gitattributes`)
      and keep `sluice export` as the only producer of `data/providers.json`.
- [ ] Unit tests for the generator with golden files for each output.
- [ ] `bundle.yaml`: bundle version, included domains, and the
      `minimum_supported` version floor DESIGN-0004 resolved on.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- A fresh checkout reproduces every file under `data/` and `docs/policies/` byte
  for byte.
- A rule added without annotations, or with a duplicate code, fails CI.
- The generator's output contains no Rego.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->

### Phase 3: Bundle build, OCI distribution, and signing

Package the library as one signed artifact and prove it evaluates as shipped.

<!--docz:tasks:start-->

#### Tasks

- [ ] Use GitHub Packages (ghcr) as the registry and write its setup guide
      against DESIGN-0004's registry contract: OCI artifact support for
      `conftest push` / `pull`, cosign signature storage, push auth from
      Actions, pull auth for consumers, tag immutability, and Renovate OCI
      datasource compatibility.
- [ ] Add worked setup examples for other registries, so users who cannot use
      ghcr have a starting point: ECR (OIDC push from Actions) and a self-hosted
      registry such as zot.
- [ ] Bundle build step: `generate --check`, `opa test`, then package policies,
      data, and `bundle.yaml`.
- [ ] Release workflow on tag: `conftest push` at the semver tag, cosign sign
      the artifact digest, then move the `stable` tag.
- [ ] Make releases immutable: refuse to overwrite an existing semver tag.
- [ ] Decide what triggers a release: every merge that changes policy or data
      cuts one, since the yank runbook in `docs/sluice-spec.md` relies on a yank
      merge rebuilding the bundle.
- [ ] Contract test: pull the built bundle with `conftest test --update` from
      the registry and evaluate the fixture corpus, so packaging bugs fail in CI
      and not in the policy stage.
- [ ] Verification recipe for consumers: resolve the tag to a digest, verify the
      cosign signature against the expected identity, then evaluate.
- [ ] Record the built bundle's digest and the manifest commit it came from in
      the release notes.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- A tag produces a pullable, signed bundle whose signature verifies against the
  release workflow's identity.
- The contract test passes against the published artifact, not the working tree.
- A change to the provider manifest produces a new bundle release with no manual
  step.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->

### Phase 4: Consumer integration

Give each enforcement point a tested way to pull, verify, and evaluate the same
bundle.

<!--docz:tasks:start-->

#### Tasks

- [ ] A pull-and-verify script (or small Go helper) that takes a pinned digest,
      verifies the signature, and unpacks to a local policy directory.
- [ ] Cached fallback per DESIGN-0004's availability decision: when the registry
      is unreachable, evaluate the last verified bundle; never skip evaluation.
- [ ] Atlantis pre-workflow hook that calls pull-and-verify and points the
      policy stage at the local directory, with a container-based harness that
      runs it outside Atlantis (Open Question 6).
- [ ] Atlantis setup docs and examples for other users: a sample server-side
      repo config with the policy stage, the pre-workflow hook wired in, where
      the pinned digest lives, and how to verify the setup with a failing plan.
- [ ] A reusable workflow for module repos: pull the pinned bundle, run
      `conftest test` over `*.tf` and fixture lock files, and report by code.
- [ ] Renovate config that bumps bundle pins through the OCI datasource.
- [ ] Version-floor rule: `warn_*` when a consumer's pinned bundle is older than
      `minimum_supported`.
- [ ] Open an issue in `donaldgifford/repo-guardian` describing the rule we want
      it to support: pull the pinned bundle, verify its signature, evaluate repo
      content (`*.tf` and lock files) against it, and warn when a repo's bundle
      pin is older than `minimum_supported`.
- [ ] Canary: a scheduled run of the `stable` bundle against known-good and
      known-violating fixtures.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- The Atlantis hook harness denies a plan that pins an unapproved provider
  version and passes a compliant one, using a bundle pulled from the registry.
- With the registry unreachable, the hook evaluates the cached bundle and says
  so in its output.
- A module repo adopts the reusable workflow with a pin and no other
  configuration.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:phase:start-->

### Phase 5: Module-source governance, exceptions, and promotion

The second policy domain, shipped in `warn`, and the path from `warn` to `deny`.

<!--docz:tasks:start-->

#### Tasks

- [ ] `policy/module-source/`: walk `configuration.module_calls` recursively and
      classify each source address.
- [ ] Allow the internal module registry hostname and `git::` sources in
      approved organizations pinned to a tag; warn on unpinned refs, unknown
      hosts, and raw HTTPS archives.
- [ ] Seed `defs/` with the initial allowed origins (Open Question 8).
- [ ] Tests with real plan fixtures containing nested module calls, plus
      expected-pass cases for each allowed form.
- [ ] Exceptions wiring: a matching, unexpired exception turns a deny into an
      annotated pass; an expired one does not.
- [ ] A rule or CI check that flags exceptions past their expiry.
- [ ] Violation reporting per Open Question 9, so the migration can be sized
      before anything is promoted.
- [ ] Document the promotion procedure: a one-line `warn_*` to `deny_*` rename,
      gated on the violation count for that cohort.
- [ ] Flip DESIGN-0004 to Implemented and this plan to Completed; `docz update`.

<!--docz:tasks:end-->

<!--docz:criteria:start-->

#### Success Criteria

- Module-source rules report every non-compliant source in the fixture corpus as
  a warning and block nothing.
- An exception with a future expiry suppresses its matching violation; the same
  exception expired does not.
- The first promotion from `warn` to `deny` is a one-line diff.

<!--docz:criteria:end-->
<!--docz:phase:end-->

---

<!--docz:file-changes:start-->

## File Changes

Paths are relative to the library's home: `examples/policy/` in this repo for
the provider slice, and the governance repo for the rest.

| File                                | Action | Description                                      |
| ----------------------------------- | ------ | ------------------------------------------------ |
| `policy/provider/*.rego`            | Create | Lock-file, plan-JSON, and source allowlist rules |
| `policy/provider/*_test.rego`       | Create | Rule tests, including expected-pass cases        |
| `policy/module-source/*.rego`       | Create | Module origin rules (`warn`)                     |
| `data/providers.json`               | Create | `sluice export` output, drift-checked            |
| `data/module_origins.json`          | Create | Generated from `defs/`                           |
| `data/exceptions.json`              | Create | Generated per Open Question 4                    |
| `defs/*.hcl`                        | Create | Generator inputs                                 |
| generator (per Open Question 3)     | Create | `generate` and `generate --check`                |
| `docs/policies/`                    | Create | Generated per-policy docs and index              |
| `bundle.yaml`                       | Create | Version, domains, `minimum_supported`            |
| `testdata/` fixtures                | Create | Lock files, plan JSON, `*.tf` inputs             |
| release and CI workflows            | Create | Test, generate check, push, sign, contract test  |
| registry setup guides               | Create | ghcr, plus ECR and zot examples                  |
| Atlantis hook, docs, examples       | Create | Hook, sample repo config, setup guide            |
| reusable workflow                   | Create | Module-repo CI check                             |
| `mise.toml`, `justfile` (this repo) | Modify | `conftest` / `opa` pins and targets, if hosted   |
| `docs/roadmap.md`                   | Modify | Workstream 4 status and home                     |

<!--docz:file-changes:end-->

<!--docz:testing:start-->

## Testing Plan

- [ ] `opa test` for every rule, with the coverage threshold enforced in CI.
- [ ] Fixture corpus: synthetic minimal inputs per rule, plus real
      `terraform show -json` output from representative configurations.
- [ ] Expected-pass cases for every rule, so policies are tested for what they
      allow as well as what they block.
- [ ] `sluice export` contract test and `data/providers.json` drift check.
- [ ] Generator golden-file tests and `generate --check` in CI.
- [ ] Bundle contract test against the published OCI artifact.
- [ ] Signature verification test, including a negative case with an unsigned or
      wrongly signed artifact.
- [ ] Atlantis hook harness test, including the registry-down fallback.
- [ ] Scheduled canary against the `stable` bundle.

<!--docz:testing:end-->

<!--docz:dependencies:start-->

## Dependencies

- `sluice export` (shipped in IMPL-0001) and a manifest to export from.
- A home for the library (Open Question 1). The roadmap resolved on a single
  governance repo, which IMPL-0004 creates in its rollout phase.
- An OCI registry and push credentials for Phase 3.
- `hclkit` for the generator; already a dependency of this repo.
- The exceptions service export, or the interim stand-in from Open Question 4.
- Atlantis deployment access and repo-guardian for the real integrations behind
  Phase 4. Coordination points, not owned here.
- A module registry publication path before module-source rules can be promoted
  to `deny`.

<!--docz:dependencies:end-->

## Open Questions

1. **Where is the library built?** The roadmap resolved on one governance repo
   for the manifest and the policy library, but that repo does not exist yet.

   **Resolved (2026-12-08): (a).** The provider slice lands here under
   `examples/policy/`; the rest is built in the governance repo.
   - a. (Recommended) Split it. The provider-allowlist slice (three rules, their
     tests, and the `sluice export` contract check) lands in this repo under
     `examples/policy/` as a tested, copyable starting point. The generator,
     other domains, and bundle pipeline are built in the governance repo, which
     starts from that slice.
   - b. Everything in the governance repo. Create it now, move this plan there,
     and keep only the `export` contract test here.
   - c. Everything in this repo for now, extracted when the governance repo
     exists.
   - Other:

2. **Which OCI registry?** DESIGN-0004 deferred this to "ECR or GitHub Packages"
   and asked for a setup guide per candidate.

   **Resolved (2026-12-08): (a) for now, with examples for others.** ghcr is the
   registry we use. The repo also carries setup examples for ECR and for a
   self-hosted registry such as zot.
   - a. (Recommended) GitHub Packages (ghcr). Push works with the workflow's own
     token, there is no AWS dependency, and it matches the sandbox-free stance
     of the work so far. Write the ECR guide only if a consumer needs it.
   - b. ECR, with OIDC push from Actions.
   - c. Write both guides first and choose afterwards, as the design describes.
   - Other:

3. **What form does the generator take?**

   **Resolved (2026-12-08): (a).** A standalone Go binary in the library's repo.
   - a. (Recommended) A standalone Go binary in the library's repo (for example
     `cmd/policygen`), built on `hclkit`. It versions with the policies it
     serves and keeps `sluice` focused on the mirror.
   - b. A `sluice` subcommand, reusing this repo's release pipeline.
   - c. A separate repository with its own releases.
   - Other:

4. **The exceptions service does not exist. What feeds `data/exceptions.json`
   meanwhile?**

   **Resolved (2026-12-08): (a).** An HCL file under `defs/` is the interim
   system of record.
   - a. (Recommended) An HCL file under `defs/` is the interim system of record:
     reviewed in PRs, rendered by the generator, with expiry enforced. ADR-0001
     holds because the JSON is still generated, and the service's export
     replaces `defs/` later without touching any rule.
   - b. Defer exceptions entirely until the service exists; every violation is
     blocking or advisory with no annotated pass.
   - c. Hand-edit `data/exceptions.json` until the service exists.
   - Other:

5. **What coverage threshold does `opa test` enforce?**

   **Resolved (2026-12-08): (a).** 90%.
   - a. (Recommended) 90%. High enough that an untested rule branch fails,
     without forcing tests for unreachable helper clauses.
   - b. 100%.
   - c. 80%.
   - Other:

6. **How far does this plan go on the Atlantis integration?**

   **Resolved (2026-12-08): (a), plus docs and examples.** Deliver the hook, the
   fallback, and the harness, and also Atlantis setup docs and examples that
   other users can follow. Wiring our own Atlantis stays a rollout task.
   - a. (Recommended) Deliver the hook script, the cached-fallback behavior, and
     a container harness that proves them. Wiring the hook into the real
     Atlantis deployment is a rollout task under roadmap workstream 5.
   - b. Include the Atlantis deployment change in this plan.
   - Other:

7. **What does this plan owe repo-guardian?** DESIGN-0004 has repo-guardian
   evaluate repo content against the same bundle and enforce the bundle version
   floor, which amounts to a new rule there.

   **Resolved (2026-12-08): a GitHub issue.** This plan opens an issue in
   `donaldgifford/repo-guardian` describing the rule to support. Building the
   rule is that project's work.
   - a. Deliver the pull-and-verify helper and a written integration contract;
     the change inside repo-guardian is tracked in that project.
   - b. Include the repo-guardian change in this plan.
   - c. Drop repo-guardian from scope until it is ready to consume a bundle.
   - Other: an issue in repo-guardian describing the rule (chosen).

8. **What are the initial allowed module origins?**

   **Resolved (2026-12-08): (a).** `github.com/donaldgifford` tag-pinned git
   sources plus a registry placeholder.
   - a. (Recommended) `git::` sources under `github.com/donaldgifford` pinned to
     a `v` tag, plus a placeholder entry for the internal module registry
     hostname. Everything else warns.
   - b. Start with an empty allowlist so every module source warns, and build
     the list from what the warnings show.
   - Other:

9. **DESIGN-0004 refers to a violation dashboard that sizes the migration. What
   stands in for it?**

   **Resolved (2026-12-08): (a).** JSON results as a CI artifact and a job
   summary by code.
   - a. (Recommended) Structured JSON results as a CI artifact, plus a job
     summary that counts violations by code. No dashboard in this plan.
   - b. Build a dashboard as part of Phase 5.
   - c. Ship results to an existing metrics system (name it under Other).
   - Other:

<!--docz:references:start-->

## References

- [DESIGN-0004](../design/0004-policy-library-generator-and-oci-distribution.md)
  Policy Library, Generator, and OCI Distribution (this plan's design)
- [ADR-0001](../adr/0001-policy-is-static-data-is-exported-input-is-never-generated.md)
  Policy Is Static, Data Is Exported, Input Is Never Generated
- [ADR-0002](../adr/0002-infrastructure-compliance-via-policy-as-code.md)
  Infrastructure Compliance via Policy-as-Code
- [DESIGN-0001](../design/0001-sluice-provider-mirror-cli.md) sluice Provider
  Mirror CLI (`export` contract)
- [IMPL-0004](0004-provider-mirror-ci-pipelines.md) Provider Mirror CI Pipelines
  (governance repo, yank flow)
- [RFC-0001](../rfc/0001-terraform-provider-cache-and-internal-provider-mirror.md)
  Terraform Provider Cache and Internal Provider Mirror
- [Working spec](../sluice-spec.md) (`export` schema, yank runbook)
- [Program roadmap](../roadmap.md) (workstream 4)

<!--docz:references:end-->
