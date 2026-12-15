#!/usr/bin/env bash
# sluice-drift.sh - The daily drift backstop.
#
# Plans the manifest against the bucket. Only sluice-apply writes the
# mirror, so after a successful apply the plan is empty; anything else is
# an out-of-band change and an incident signal.
#
#   plan exit 0  no drift: close the open drift issue, if any; exit 0
#   plan exit 2  drift: open or update the one drift issue, call the
#                webhook if set; exit 2 so the run shows red
#   plan exit 1  the backstop itself failed; exit 1
#
# Environment:
#   CONFIG_DIR         manifest directory (default approved-providers)
#   ISSUE_SINK         "github" (default) manages the drift issue with gh;
#                      "none" only writes the job summary
#   DRIFT_LABEL        label that marks the drift issue (default sluice-drift)
#   ALERT_WEBHOOK_URL  optional: POSTed {"text": ...} on drift (Slack-style)
#   GH_TOKEN           for gh: issues write
#   SLUICE_S3_ENDPOINT, SLUICE_S3_PATH_STYLE   backend profile, read by sluice

set -euo pipefail

config_dir="${CONFIG_DIR:-approved-providers}"
sink="${ISSUE_SINK:-github}"
label="${DRIFT_LABEL:-sluice-drift}"
summary="${GITHUB_STEP_SUMMARY:-/dev/null}"
out_dir="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/sluice-drift"
mkdir -p "${out_dir}"
run_url="${GITHUB_SERVER_URL:-}/${GITHUB_REPOSITORY:-}/actions/runs/${GITHUB_RUN_ID:-}"

set +e
sluice plan --config-dir "${config_dir}" --json --detailed-exitcode >"${out_dir}/plan.json"
code=$?
set -e

case "${code}" in
  0 | 2) ;;
  *)
    echo "::error::sluice-drift: the backstop plan failed (exit ${code}); drift is unknown"
    echo "### Drift backstop failed (exit ${code}); see the step log." >>"${summary}"
    exit "${code}"
    ;;
esac

sluice render-plan "${out_dir}/plan.json" --title "Mirror drift" --out "${out_dir}/plan.md"
cat "${out_dir}/plan.md" >>"${summary}"

# open_issue prints the number of the open drift issue, if there is one.
open_issue() {
  gh issue list --label "${label}" --state open --limit 1 --json number --jq '.[0].number // empty'
}

if ((code == 0)); then
  echo "sluice-drift: no drift"
  if [[ "${sink}" == "github" ]]; then
    issue="$(open_issue)"
    if [[ -n "${issue}" ]]; then
      gh issue close "${issue}" --comment "The mirror matches the manifest again as of [this run](${run_url})."
    fi
  fi
  exit 0
fi

echo "::error::sluice-drift: the mirror does not match the manifest"
if [[ "${sink}" == "github" ]]; then
  {
    echo "The daily backstop found the mirror bucket out of step with the manifest."
    echo "Only the apply workflow writes the mirror, so this is out-of-band change:"
    echo "treat it as an incident until explained."
    echo
    cat "${out_dir}/plan.md"
    echo
    echo "Last seen by [run ${GITHUB_RUN_ID:-}](${run_url}). This issue closes itself when the plan is empty again."
  } >"${out_dir}/issue.md"
  gh label create "${label}" --color B60205 --description "sluice mirror drift" --force >/dev/null
  issue="$(open_issue)"
  if [[ -n "${issue}" ]]; then
    gh issue edit "${issue}" --body-file "${out_dir}/issue.md" >/dev/null
  else
    gh issue create --title "Mirror drift detected" --label "${label}" --body-file "${out_dir}/issue.md" >/dev/null
  fi
fi

if [[ -n "${ALERT_WEBHOOK_URL:-}" ]]; then
  text="sluice drift: the mirror does not match the manifest. ${run_url}"
  jq -n --arg text "${text}" '{text: $text}' \
    | curl -fsS --retry 3 -X POST -H 'Content-Type: application/json' --data @- "${ALERT_WEBHOOK_URL}" >/dev/null \
    || echo "::warning::sluice-drift: the alert webhook call failed"
fi
exit 2
