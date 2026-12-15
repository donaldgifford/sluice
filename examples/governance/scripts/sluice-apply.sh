#!/usr/bin/env bash
# sluice-apply.sh - Apply the manifest on merge, with retry, conflict
# handling, and a signed run record.
#
#   exit 0  applied, or nothing to do
#   exit 3  another writer changed the mirror first: the fresh plan is in
#           the job summary and a human decides (no retry)
#   exit 1  failed after APPLY_ATTEMPTS tries (registry outage, bad
#           credentials, ...). The mirror keeps serving what it had: sluice
#           writes index.json last, so a failed apply never changes it.
#
# Every try writes its own attested record under _meta/runs/: the first as
# <run>-<attempt>, retries as <run>-<attempt>-r<n>. The last one is the
# run's outcome.
#
# Environment:
#   CONFIG_DIR              manifest directory (default approved-providers)
#   COSIGN_KEY              cosign key reference; empty signs keyless (OIDC)
#   APPLY_ATTEMPTS          tries before giving up (default 3)
#   APPLY_BACKOFF_SECONDS   first retry delay, doubled per retry (default 30)
#   ALLOW_UNVERSIONED       "true" for backends without conditional writes
#   RUN_ID                  run record key (default $GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT)
#   SLUICE_S3_ENDPOINT, SLUICE_S3_PATH_STYLE   backend profile, read by sluice

set -euo pipefail

config_dir="${CONFIG_DIR:-approved-providers}"
attempts="${APPLY_ATTEMPTS:-3}"
backoff="${APPLY_BACKOFF_SECONDS:-30}"
summary="${GITHUB_STEP_SUMMARY:-/dev/null}"
base_id="${RUN_ID:-${GITHUB_RUN_ID:-}-${GITHUB_RUN_ATTEMPT:-1}}"
[[ "${base_id}" != -* ]] || {
  echo "::error::sluice-apply: set RUN_ID or run under GitHub Actions" >&2
  exit 1
}

args=(--config-dir "${config_dir}" --auto-approve --attest-run)
[[ -n "${COSIGN_KEY:-}" ]] && args+=(--cosign-key "${COSIGN_KEY}")
[[ "${ALLOW_UNVERSIONED:-false}" == "true" ]] && args+=(--allow-unversioned-backend)

try=1
while true; do
  run_id="${base_id}"
  ((try > 1)) && run_id="${base_id}-r${try}"

  set +e
  sluice apply "${args[@]}" --run-id "${run_id}"
  code=$?
  set -e

  case "${code}" in
    0)
      echo "### sluice apply: done (run record \`_meta/runs/${run_id}.json\`)" >>"${summary}"
      exit 0
      ;;
    3)
      # Someone else wrote index.json between plan and commit. Retrying
      # blind could fight them; show the current diff and stop.
      echo "::error::sluice-apply: the mirror changed during apply (exit 3); re-planned for review"
      {
        echo "### sluice apply: conflict"
        echo
        echo "Another writer changed the mirror while this apply ran. Nothing of"
        echo "this run reached index.json. The plan against the mirror as it is now:"
        echo
      } >>"${summary}"
      if sluice plan --config-dir "${config_dir}" --json >"${RUNNER_TEMP:-/tmp}/sluice-replan.json"; then
        sluice render-plan "${RUNNER_TEMP:-/tmp}/sluice-replan.json" --title "Fresh plan" >>"${summary}"
      else
        echo "The re-plan failed too; see the step log." >>"${summary}"
      fi
      exit 3
      ;;
  esac

  if ((try >= attempts)); then
    echo "::error::sluice-apply: failed after ${try} tries (last exit ${code})"
    {
      echo "### sluice apply: failed"
      echo
      echo "Gave up after ${try} tries; the mirror still serves what it had before."
      echo "Each try's record is under \`_meta/runs/${base_id}*\`."
    } >>"${summary}"
    exit "${code}"
  fi
  delay=$((backoff * (1 << (try - 1))))
  echo "::warning::sluice-apply: try ${try} failed (exit ${code}); retrying in ${delay}s"
  sleep "${delay}"
  try=$((try + 1))
done
