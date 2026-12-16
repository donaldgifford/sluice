#!/usr/bin/env bash
# plan-comment.sh - Run sluice validate and plan, render the plan as
# Markdown, write it to the job summary, and keep one sticky PR comment.
#
# Called by actions/plan-comment/action.yml; sluice must be on PATH (use
# actions/setup first).
#
# Inputs (environment):
#   CONFIG_DIR / CONFIG_FILE  exactly one: the manifest to plan
#   COMMENT                   "true" to post the sticky PR comment
#   COMMENT_ID                distinguishes several plans on one PR
#   TITLE                     heading for the rendered plan
#   S3_ENDPOINT, S3_PATH_STYLE  optional backend overrides
#   GH_TOKEN                  token for the comment (pull-requests: write)
#
# Exit status follows the plan: 0 for no changes and for changes present,
# 1 when validate or plan fails.

set -euo pipefail

die() {
  echo "::error::sluice plan-comment: $*" >&2
  exit 1
}

command -v sluice >/dev/null || die "sluice is not on PATH; run donaldgifford/sluice/actions/setup first"

args=()
if [[ -n "${CONFIG_DIR:-}" && -n "${CONFIG_FILE:-}" ]]; then
  die "set only one of config-dir and config-file"
elif [[ -n "${CONFIG_DIR:-}" ]]; then
  args+=(--config-dir "${CONFIG_DIR}")
elif [[ -n "${CONFIG_FILE:-}" ]]; then
  args+=(--config-file "${CONFIG_FILE}")
else
  die "one of config-dir or config-file is required"
fi
[[ -n "${S3_ENDPOINT:-}" ]] && args+=(--s3-endpoint "${S3_ENDPOINT}")
[[ "${S3_PATH_STYLE:-false}" == "true" ]] && args+=(--s3-path-style)

out_dir="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/sluice-plan-${COMMENT_ID:-default}"
mkdir -p "${out_dir}"
plan_json="${out_dir}/plan.json"
plan_md="${out_dir}/plan.md"
summary="${GITHUB_STEP_SUMMARY:-/dev/null}"

set_output() {
  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    echo "$1=$2" >>"${GITHUB_OUTPUT}"
  fi
}
set_output plan-json "${plan_json}"
set_output plan-markdown "${plan_md}"

if ! sluice validate "${args[@]}"; then
  set_output exitcode 1
  set_output has-changes false
  die "the manifest does not validate"
fi

set +e
sluice plan "${args[@]}" --json --detailed-exitcode >"${plan_json}"
code=$?
set -e
set_output exitcode "${code}"

case "${code}" in
  0) has_changes=false ;;
  2) has_changes=true ;;
  *)
    set_output has-changes false
    {
      echo "### ${TITLE:-sluice plan}"
      echo
      echo "\`sluice plan\` failed with exit ${code}; see the step log."
    } >>"${summary}"
    die "sluice plan failed with exit ${code}"
    ;;
esac
set_output has-changes "${has_changes}"

sluice render-plan "${plan_json}" --title "${TITLE:-sluice plan}" --out "${plan_md}"
cat "${plan_md}" >>"${summary}"

if [[ "${COMMENT:-true}" != "true" ]]; then
  exit 0
fi

pr="$(jq -r '.pull_request.number // empty' "${GITHUB_EVENT_PATH:-/dev/null}" 2>/dev/null || true)"
if [[ -z "${pr}" ]]; then
  echo "sluice plan-comment: not a pull request event; the plan is in the job summary"
  exit 0
fi

# The hidden marker finds this action's previous comment, so the PR
# carries one current plan instead of a history.
marker="<!-- sluice-plan-comment:${COMMENT_ID:-default} -->"
body="${out_dir}/comment.md"
run_url="${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}"
{
  echo "${marker}"
  cat "${plan_md}"
  echo
  echo "<sub>Updated by [run ${GITHUB_RUN_ID}](${run_url}) for ${GITHUB_SHA:0:7}.</sub>"
} >"${body}"

existing="$(gh api --paginate "repos/${GITHUB_REPOSITORY}/issues/${pr}/comments" \
  --jq ".[] | select(.body | startswith(\"${marker}\")) | .id" 2>/dev/null | head -n1 || true)"

# A fork PR's token is read-only, so the write fails. The plan is already
# in the job summary; warn instead of failing the check.
if [[ -n "${existing}" ]]; then
  gh api --method PATCH "repos/${GITHUB_REPOSITORY}/issues/comments/${existing}" \
    -F "body=@${body}" >/dev/null \
    || echo "::warning::sluice plan-comment: could not update the PR comment (read-only token?); the plan is in the job summary"
else
  gh api --method POST "repos/${GITHUB_REPOSITORY}/issues/${pr}/comments" \
    -F "body=@${body}" >/dev/null \
    || echo "::warning::sluice plan-comment: could not post the PR comment (read-only token?); the plan is in the job summary"
fi
