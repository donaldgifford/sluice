#!/usr/bin/env bash
# renovate-fixtures.sh - Check the Renovate configs in
# examples/governance/renovate against their fixtures, in the official
# Renovate image:
#
#   1. validate  renovate-config-validator --strict on both configs
#   2. inflow    the fixture manifest gets an upstream version it does
#                not list yet, appended after its last entry
#   3. outflow   the fixture consumer is offered only what the canned
#                mirror index.json serves (3.2.3, not upstream's latest)
#   4. yank      with 3.2.3 removed from the index, nothing is offered
#
# Usage: ./scripts/renovate-fixtures.sh
# Requirements: docker, jq, python3, and network access to the public
# Terraform and OpenTofu registries (inflow looks up real versions).

set -euo pipefail

IMAGE="${RENOVATE_IMAGE:-ghcr.io/renovatebot/renovate:45.38.0}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXAMPLE="${REPO_ROOT}/examples/governance/renovate"
PORT="${RENOVATE_FIXTURE_PORT:-8765}"

log() { printf '\033[0;34mrenovate>\033[0m %s\n' "$*"; }
die() {
  printf '\033[0;31mrenovate>\033[0m %s\n' "$*" >&2
  exit 1
}

for dep in docker jq python3; do
  command -v "${dep}" >/dev/null || die "missing dependency: ${dep}"
done

WORKDIR="$(mktemp -d)"
SERVER_PID=""
cleanup() {
  [[ -n "${SERVER_PID}" ]] && kill "${SERVER_PID}" 2>/dev/null
  rm -rf "${WORKDIR}" 2>/dev/null || true
}
trap cleanup EXIT

# renovate_lookup CONFIG FIXTURE_DIR: a lookup-only dry run; prints the
# package files with their proposed updates as JSON.
renovate_lookup() {
  docker run --rm --add-host=host.docker.internal:host-gateway \
    -v "${EXAMPLE}:/cfg:ro" -v "$1:/renovate.json:ro" -w "/cfg/fixtures/$2" \
    -e RENOVATE_CONFIG_FILE=/renovate.json -e LOG_LEVEL=debug -e LOG_FORMAT=json \
    "${IMAGE}" --platform=local --dry-run=lookup 2>&1 \
    | jq -c 'select(.msg == "packageFiles with updates") | .config'
}

# serve_mirror DIR: serve DIR as the mirror on PORT.
serve_mirror() {
  [[ -n "${SERVER_PID}" ]] && kill "${SERVER_PID}" 2>/dev/null
  python3 -m http.server -d "$1" "${PORT}" >/dev/null 2>&1 &
  SERVER_PID=$!
  for _ in $(seq 50); do
    curl -sf "http://localhost:${PORT}/" >/dev/null && return 0
    sleep 0.1
  done
  die "the fixture mirror did not start on port ${PORT}"
}

log "1. validate"
docker run --rm -v "${EXAMPLE}:/cfg:ro" -w /cfg --entrypoint renovate-config-validator \
  "${IMAGE}" --strict governance.json consumer.json >/dev/null || die "a config does not validate"

log "2. inflow"
inflow="$(renovate_lookup "${EXAMPLE}/governance.json" governance)"
for dep in registry.terraform.io/hashicorp/null registry.terraform.io/hashicorp/random \
  registry.opentofu.org/hashicorp/time; do
  jq -e --arg d "${dep}" '.regex[].deps[] | select(.depName == $d)
    | (.updates | length > 0) and (.replaceString | endswith("]"))' <<<"${inflow}" >/dev/null \
    || die "inflow proposed no addition for ${dep}"
done
jq -e '.regex[].deps[] | select(.depName == "registry.opentofu.org/hashicorp/time")
  | .registryUrls == ["https://registry.opentofu.org/"]' <<<"${inflow}" >/dev/null \
  || die "the OpenTofu provider was not looked up in the OpenTofu registry"

log "3. outflow"
sed "s#https://mirror.example.com#http://host.docker.internal:${PORT}#" \
  "${EXAMPLE}/consumer.json" >"${WORKDIR}/consumer.json"
serve_mirror "${EXAMPLE}/fixtures/mirror"
offered="$(renovate_lookup "${WORKDIR}/consumer.json" consumer \
  | jq -c '[.terraform[].deps[] | select(.depName == "null") | .updates[].newVersion]')"
[[ "${offered}" == '["3.2.3"]' ]] || die "outflow offered ${offered}, want only the mirrored 3.2.3"

log "4. yank"
mkdir -p "${WORKDIR}/yanked/registry.terraform.io/hashicorp/null"
jq -c 'del(.versions["3.2.3"])' "${EXAMPLE}/fixtures/mirror/registry.terraform.io/hashicorp/null/index.json" \
  >"${WORKDIR}/yanked/registry.terraform.io/hashicorp/null/index.json"
serve_mirror "${WORKDIR}/yanked"
offered="$(renovate_lookup "${WORKDIR}/consumer.json" consumer \
  | jq -c '[.terraform[].deps[] | select(.depName == "null") | .updates[].newVersion]')"
[[ "${offered}" == '[]' ]] || die "outflow still offered ${offered} after the yank"

log "OK: both configs validate; inflow appends, outflow offers only mirrored versions"
