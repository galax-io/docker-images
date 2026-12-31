#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

# Carries GALAXIO_CLI_VERSION of .github/versions.env to every other place: the checksums of that release into
# versions.env, both into the Dockerfile defaults, the README and the pages of docs/. The bot runs it after it has
# changed the version (renovate.json); after a change by hand run it yourself. check-inputs.sh compares the files.
#
# Usage: update-pins.sh [REPO_ROOT]

cd "${1:-$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"

env_file=.github/versions.env
targets=("${env_file}" java.Dockerfile gatling-builder.Dockerfile README.md docs/*/*.md)

pinned() {
  sed -n "s/^$1=//p" "${env_file}"
}

version="$(pinned GALAXIO_CLI_VERSION)"
previous="$(sed -n 's/^ARG GALAXIO_CLI_VERSION=//p' java.Dockerfile)"
[[ "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "${previous}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  printf 'update-pins: no version of galaxio-cli to carry\n' >&2
  exit 1
}

sums="$(curl -fsSL --retry 5 --retry-all-errors --proto '=https' \
  "https://github.com/galax-io/galaxio-cli/releases/download/v${version}/checksums.txt")"

checksum() {
  local sum
  sum="$(awk -v name="galaxio_${version}_linux_$1.tar.gz" '$2 == name { print $1 }' <<<"${sums}")"
  [[ "${sum}" =~ ^[0-9a-f]{64}$ ]] || {
    printf 'update-pins: the release v%s has no checksum for linux_%s\n' "${version}" "$1" >&2
    return 1
  }
  printf '%s' "${sum}"
}

amd64="$(checksum amd64)"
arm64="$(checksum arm64)"
old_amd64="$(pinned GALAXIO_CLI_CHECKSUM)"
old_arm64="$(pinned GALAXIO_CLI_CHECKSUM_ARM64)"

for file in "${targets[@]}"; do
  updated="$(sed \
    -e "s/${old_amd64}/${amd64}/g" \
    -e "s/${old_arm64}/${arm64}/g" \
    -e "s/\(GALAXIO_CLI_VERSION=\)${previous//./\\.}/\1${version}/g" \
    -e "s/\(\`GALAXIO_CLI_VERSION\` | \`\)${previous//./\\.}\`/\1${version}\`/g" \
    -e "s/\(\`galaxio\` (*\`\)${previous//./\\.}\`/\1${version}\`/g" \
    "${file}")"
  printf '%s\n' "${updated}" >"${file}"
done
