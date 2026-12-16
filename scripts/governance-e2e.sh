#!/usr/bin/env bash
# governance-e2e.sh - Run the reference approved-versions pipeline
# (examples/governance) against LocalStack, using the pipeline's own
# scripts and actions:
#
#   1. plan          the plan-comment action's script (standalone): exit 2
#   2. apply         scripts/sluice-apply.sh: publishes and attests
#   3. attest        the _meta/runs/ record verifies with cosign
#   4. re-plan       empty
#   5. backstop      scripts/sluice-drift.sh: no drift
#   6. queue         two applies started together, serialized by a lock
#                    standing in for the concurrency group: both succeed,
#                    the second records no_changes
#   7. outage        a registry that does not resolve: apply retries, then
#                    fails, and index.json is untouched
#   8. drift         an out-of-band bucket write turns the backstop red
#
# Usage: ./scripts/governance-e2e.sh
# Requirements: a built build/bin/sluice (just build), cosign 2.x, aws,
# jq, and LocalStack on SLUICE_LOCALSTACK_ENDPOINT (default
# http://localhost:4566).

set -euo pipefail

ENDPOINT="${SLUICE_LOCALSTACK_ENDPOINT:-http://localhost:4566}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SLUICE_BIN_DIR="${REPO_ROOT}/build/bin"
TYPE="https://github.com/donaldgifford/sluice/apply-run/v1"

log() { printf '\033[0;34mgovernance>\033[0m %s\n' "$*"; }
die() {
  printf '\033[0;31mgovernance>\033[0m %s\n' "$*" >&2
  exit 1
}

for dep in aws cosign jq; do
  command -v "${dep}" >/dev/null || die "missing dependency: ${dep}"
done
[[ -x "${SLUICE_BIN_DIR}/sluice" ]] || die "build/bin/sluice not built — run 'just build' first"
curl -sf "${ENDPOINT}/_localstack/health" >/dev/null || die "LocalStack not reachable at ${ENDPOINT}"

WORKDIR="$(mktemp -d)"
trap 'rm -rf "${WORKDIR}" 2>/dev/null || true' EXIT

export PATH="${SLUICE_BIN_DIR}:${PATH}"
export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1
export SLUICE_S3_ENDPOINT="${ENDPOINT}" SLUICE_S3_PATH_STYLE=true
export COSIGN_PASSWORD="${COSIGN_PASSWORD:-sluice-e2e}"
export RUNNER_TEMP="${WORKDIR}/tmp"
mkdir -p "${RUNNER_TEMP}"
ls_aws() { aws --endpoint-url "${ENDPOINT}" "$@"; }

# --- The governance repo, as a copy would look ------------------------
BUCKET="sluice-governance-$(date +%s)"
GOV="${WORKDIR}/governance"
cp -R "${REPO_ROOT}/examples/governance" "${GOV}"
sed -i.bak "s/bucket    = \"org-tf-mirror\"/bucket    = \"${BUCKET}\"/" "${GOV}/approved-providers/mirror.hcl"
rm "${GOV}/approved-providers/mirror.hcl.bak"
grep -q "\"${BUCKET}\"" "${GOV}/approved-providers/mirror.hcl" || die "could not point the manifest at ${BUCKET}"
cd "${GOV}"

log "creating versioned bucket ${BUCKET}"
ls_aws s3api create-bucket --bucket "${BUCKET}" >/dev/null
ls_aws s3api put-bucket-versioning --bucket "${BUCKET}" --versioning-configuration Status=Enabled
(cd "${WORKDIR}" && cosign generate-key-pair >/dev/null 2>&1)
export COSIGN_KEY="${WORKDIR}/cosign.key"
export APPLY_BACKOFF_SECONDS=1

# The workflows' shared concurrency group is the queue under test in step 6.
for wf in sluice-apply sluice-drift; do
  group="$(grep -A2 '^concurrency:' ".github/workflows/${wf}.yml")"
  if ! grep -q 'group: sluice-mirror' <<<"${group}" || ! grep -q 'cancel-in-progress: false' <<<"${group}"; then
    die "${wf}.yml is not in the sluice-mirror group with cancel-in-progress: false"
  fi
done

# --- 1. Plan, through the plan-comment action's script ----------------
log "1. plan (plan-comment action, standalone)"
plan_out="${WORKDIR}/plan-outputs"
GITHUB_OUTPUT="${plan_out}" GITHUB_STEP_SUMMARY="${WORKDIR}/plan-summary.md" \
  CONFIG_DIR=approved-providers COMMENT=false \
  "${REPO_ROOT}/actions/plan-comment/plan-comment.sh"
grep -qx 'exitcode=2' "${plan_out}" || die "first plan did not report changes: $(cat "${plan_out}")"
grep -q 'hashicorp/null' "${WORKDIR}/plan-summary.md" || die "plan summary does not show the canary"

# --- 2. Apply, through the apply script --------------------------------
log "2. apply (scripts/sluice-apply.sh)"
RUN_ID=ci-1 GITHUB_STEP_SUMMARY="${WORKDIR}/apply-summary.md" scripts/sluice-apply.sh

# --- 3. The run record verifies ---------------------------------------
log "3. verify the run attestation"
ls_aws s3 cp "s3://${BUCKET}/_meta/runs/ci-1.json" "${WORKDIR}/ci-1.json" >/dev/null
ls_aws s3 cp "s3://${BUCKET}/_meta/runs/ci-1.json.sigstore.json" "${WORKDIR}/ci-1.bundle" >/dev/null
[[ "$(jq -r .outcome "${WORKDIR}/ci-1.json")" == applied ]] || die "run record outcome is not applied"
cosign verify-blob-attestation --key "${WORKDIR}/cosign.pub" --type "${TYPE}" \
  --bundle "${WORKDIR}/ci-1.bundle" --new-bundle-format "${WORKDIR}/ci-1.json" >/dev/null 2>&1 \
  || die "run attestation does not verify"

# --- 4. Re-plan is empty ----------------------------------------------
log "4. re-plan"
sluice plan --config-dir approved-providers --detailed-exitcode >/dev/null \
  || die "the plan after apply is not empty"

# --- 5. The backstop sees no drift -------------------------------------
log "5. drift backstop (scripts/sluice-drift.sh)"
ISSUE_SINK=none GITHUB_STEP_SUMMARY="${WORKDIR}/drift-0.md" scripts/sluice-drift.sh \
  || die "the backstop reported drift on a clean mirror"

# --- 6. Two applies queue ----------------------------------------------
# GitHub's concurrency group runs one job per group at a time; a lock
# directory gives these two the same discipline.
log "6. two applies started together queue"
cat >approved-providers/opentofu.hcl <<'EOF'
provider "registry.opentofu.org/hashicorp/null" {
  versions = ["3.2.4"]
}
EOF
queued_apply() {
  until mkdir "${WORKDIR}/group.lock" 2>/dev/null; do sleep 0.2; done
  RUN_ID="$1" GITHUB_STEP_SUMMARY=/dev/null scripts/sluice-apply.sh >"${WORKDIR}/$1.log" 2>&1
  local code=$?
  rmdir "${WORKDIR}/group.lock"
  return "${code}"
}
queued_apply ci-q1 &
first=$!
queued_apply ci-q2 &
second=$!
wait "${first}" || die "the first queued apply failed: $(tail -5 "${WORKDIR}/ci-q1.log")"
wait "${second}" || die "the second queued apply failed: $(tail -5 "${WORKDIR}/ci-q2.log")"
outcomes="$(for id in ci-q1 ci-q2; do
  ls_aws s3 cp "s3://${BUCKET}/_meta/runs/${id}.json" - | jq -r .outcome
done | sort | tr '\n' ' ')"
[[ "${outcomes}" == "applied no_changes " ]] \
  || die "queued applies recorded '${outcomes}', want one applied and one no_changes"

# --- 7. Registry outage: retry, fail, index untouched -------------------
log "7. registry outage"
index_key="registry.terraform.io/hashicorp/null/index.json"
before="$(ls_aws s3api head-object --bucket "${BUCKET}" --key "${index_key}" --query ETag --output text)"
cat >approved-providers/outage.hcl <<'EOF'
# .invalid never resolves: this registry is down for the whole test.
provider "registry.outage.invalid/hashicorp/null" {
  versions = ["3.2.4"]
}
EOF
if RUN_ID=ci-outage APPLY_ATTEMPTS=2 GITHUB_STEP_SUMMARY=/dev/null scripts/sluice-apply.sh \
  >"${WORKDIR}/outage.log" 2>&1; then
  die "apply succeeded against an unreachable registry"
fi
grep -q 'retrying' "${WORKDIR}/outage.log" || die "the outage was not retried"
after="$(ls_aws s3api head-object --bucket "${BUCKET}" --key "${index_key}" --query ETag --output text)"
[[ "${before}" == "${after}" ]] || die "a failed apply changed ${index_key}"
[[ "$(ls_aws s3 cp "s3://${BUCKET}/_meta/runs/ci-outage-r2.json" - | jq -r .outcome)" == failed ]] \
  || die "the last outage try did not record outcome failed"
rm approved-providers/outage.hcl

# --- 8. Out-of-band write turns the backstop red ------------------------
log "8. out-of-band write"
src=registry.terraform.io/hashicorp/null
ls_aws s3 cp "s3://${BUCKET}/${src}/index.json" - \
  | jq -c '.versions["9.9.9"] = {}' \
  | ls_aws s3 cp - "s3://${BUCKET}/${src}/index.json" >/dev/null
echo '{"archives":{"linux_amd64":{"url":"terraform-provider-null_9.9.9_linux_amd64.zip","hashes":["h1:x"]}}}' \
  | ls_aws s3 cp - "s3://${BUCKET}/${src}/9.9.9.json" >/dev/null
set +e
ISSUE_SINK=none GITHUB_STEP_SUMMARY="${WORKDIR}/drift-1.md" scripts/sluice-drift.sh >/dev/null 2>&1
code=$?
set -e
[[ "${code}" == 2 ]] || die "the backstop exited ${code} after an out-of-band write, want 2"
# shellcheck disable=SC2016 # literal backticks in the Markdown row
grep -qF '| remove (yank) | `9.9.9` |' "${WORKDIR}/drift-1.md" \
  || die "the drift summary does not show the out-of-band version: $(cat "${WORKDIR}/drift-1.md")"

log "OK: plan, apply, attest, re-plan, backstop, queue, outage, and drift all behave"
