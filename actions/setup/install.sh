#!/usr/bin/env bash
# install.sh - Install a pinned, verified sluice and a compatible cosign.
#
# Called by actions/setup/action.yml. Downloads the sluice release archive
# for this runner, verifies checksums.txt against its GPG signature and the
# archive against checksums.txt, and only then unpacks it. Nothing from the
# archive runs before both checks pass.
#
# Inputs (environment):
#   SLUICE_VERSION   required; 0.3.0 or v0.3.0. "latest" is rejected.
#   COSIGN_VERSION   cosign to install when none suitable is on PATH.
#   RELEASE_URL      override for the release download base (tests).
#   SIGNING_KEY      path to the release signing public key.
#
# Outputs: appends sluice-path, cosign-path, and version to $GITHUB_OUTPUT
# and the install directory to $GITHUB_PATH when those are set.

set -euo pipefail

# The cosign floor `sluice apply` preflights: major 2, minor at least 4.
readonly COSIGN_MAJOR=2
readonly COSIGN_MIN_MINOR=4
readonly SIGNING_FINGERPRINT="C47D59D86FC24BAEC5BB32712E2CEA0BC2BD8D59"

die() {
  echo "::error::sluice setup: $*" >&2
  exit 1
}

# cosign_ok PATH succeeds when PATH is a cosign 2.x with minor >= 4.
cosign_ok() {
  local v major minor
  v="$("$1" version 2>/dev/null | awk '/^GitVersion:/ {print $2}')"
  v="${v#v}"
  [[ "${v}" =~ ^([0-9]+)\.([0-9]+)\. ]] || return 1
  major="${BASH_REMATCH[1]}"
  minor="${BASH_REMATCH[2]}"
  ((major == COSIGN_MAJOR && minor >= COSIGN_MIN_MINOR))
}

version="${SLUICE_VERSION:-}"
version="${version#v}"
[[ -n "${version}" ]] || die "the version input is required"
[[ "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] \
  || die "version must be an exact release such as 0.3.0, got '${SLUICE_VERSION}' (there is no 'latest')"

cosign_version="${COSIGN_VERSION:-2.6.1}"
cosign_version="${cosign_version#v}"
[[ "${cosign_version}" =~ ^([0-9]+)\.([0-9]+)\.[0-9]+$ ]] \
  || die "cosign-version must be an exact release such as 2.6.1, got '${COSIGN_VERSION}'"
if ((BASH_REMATCH[1] != COSIGN_MAJOR || BASH_REMATCH[2] < COSIGN_MIN_MINOR)); then
  die "cosign-version ${cosign_version} is not supported: sluice apply needs cosign ${COSIGN_MAJOR}.x at ${COSIGN_MAJOR}.${COSIGN_MIN_MINOR} or later"
fi

case "${RUNNER_OS:-$(uname -s)}" in
  Linux) os=linux ;;
  macOS | Darwin) os=darwin ;;
  *) die "unsupported OS '${RUNNER_OS:-$(uname -s)}': sluice ships linux and darwin archives" ;;
esac
case "${RUNNER_ARCH:-$(uname -m)}" in
  X64 | x86_64 | amd64) arch=amd64 ;;
  ARM64 | arm64 | aarch64) arch=arm64 ;;
  *) die "unsupported architecture '${RUNNER_ARCH:-$(uname -m)}'" ;;
esac

for dep in curl gpg tar; do
  command -v "${dep}" >/dev/null || die "missing dependency: ${dep}"
done
if command -v sha256sum >/dev/null; then
  sha256() { sha256sum "$1" | awk '{print $1}'; }
elif command -v shasum >/dev/null; then
  sha256() { shasum -a 256 "$1" | awk '{print $1}'; }
else
  die "missing dependency: sha256sum or shasum"
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
signing_key="${SIGNING_KEY:-${script_dir}/release-signing-key.asc}"
[[ -f "${signing_key}" ]] || die "signing key not found at ${signing_key}"

base="${RELEASE_URL:-https://github.com/donaldgifford/sluice/releases/download/v${version}}"
archive="sluice_${version}_${os}_${arch}.tar.gz"
install_root="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/sluice-setup"
bin_dir="${install_root}/bin"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

fetch() {
  curl -fsSL --retry 3 -o "${work}/$1" "${base}/$1" \
    || die "downloading $1 from ${base} failed"
}

echo "sluice setup: downloading sluice ${version} for ${os}/${arch}"
fetch checksums.txt
fetch checksums.txt.sig
fetch "${archive}"

# 1. The checksum file must carry a good signature from the release key,
#    checked in a throwaway keyring so the runner's own keys play no part.
export GNUPGHOME="${work}/gnupg"
mkdir -m 700 "${GNUPGHOME}"
gpg --batch --quiet --import "${signing_key}" 2>/dev/null \
  || die "importing the release signing key failed"
gpg --batch --status-fd 1 --verify "${work}/checksums.txt.sig" "${work}/checksums.txt" \
  2>/dev/null >"${work}/gpg-status" || true
grep -q "^\[GNUPG:\] VALIDSIG ${SIGNING_FINGERPRINT} " "${work}/gpg-status" \
  || die "checksums.txt is not signed by the sluice release key ${SIGNING_FINGERPRINT}"

# 2. The archive must match its line in the now-trusted checksum file.
want="$(awk -v f="${archive}" '$2 == f {print $1}' "${work}/checksums.txt")"
[[ -n "${want}" ]] || die "${archive} is not listed in checksums.txt"
got="$(sha256 "${work}/${archive}")"
[[ "${got}" == "${want}" ]] \
  || die "${archive} checksum mismatch: checksums.txt says ${want}, the download is ${got}"

mkdir -p "${bin_dir}"
tar -xzf "${work}/${archive}" -C "${work}" sluice
install -m 0755 "${work}/sluice" "${bin_dir}/sluice"
echo "sluice setup: verified and installed $("${bin_dir}/sluice" --version)"

# cosign: keep a suitable one already on PATH, otherwise install the pinned
# release, checked against cosign's own published checksums.
cosign_path="$(command -v cosign || true)"
if [[ -n "${cosign_path}" ]] && cosign_ok "${cosign_path}"; then
  echo "sluice setup: using cosign at ${cosign_path}"
else
  cosign_bin="cosign-${os}-${arch}"
  cosign_base="https://github.com/sigstore/cosign/releases/download/v${cosign_version}"
  echo "sluice setup: installing cosign ${cosign_version}"
  curl -fsSL --retry 3 -o "${work}/${cosign_bin}" "${cosign_base}/${cosign_bin}" \
    || die "downloading cosign ${cosign_version} failed"
  curl -fsSL --retry 3 -o "${work}/cosign_checksums.txt" "${cosign_base}/cosign_checksums.txt" \
    || die "downloading cosign checksums failed"
  want="$(awk -v f="${cosign_bin}" '$2 == f {print $1}' "${work}/cosign_checksums.txt")"
  [[ -n "${want}" && "$(sha256 "${work}/${cosign_bin}")" == "${want}" ]] \
    || die "cosign ${cosign_version} checksum mismatch"
  install -m 0755 "${work}/${cosign_bin}" "${bin_dir}/cosign"
  cosign_path="${bin_dir}/cosign"
  cosign_ok "${cosign_path}" || die "installed cosign does not report version ${cosign_version}"
fi

if [[ -n "${GITHUB_PATH:-}" ]]; then
  echo "${bin_dir}" >>"${GITHUB_PATH}"
fi
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "sluice-path=${bin_dir}/sluice"
    echo "cosign-path=${cosign_path}"
    echo "version=${version}"
  } >>"${GITHUB_OUTPUT}"
fi
