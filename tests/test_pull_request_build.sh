#!/usr/bin/env bash

# A pull request writes nothing to Docker Hub: only a run of pull-request-build.yml started by hand pushes. Both it and
# build.yml build the Gatling chain and nothing of the former agent images.
# Usage: tests/test_pull_request_build.sh [PULL_REQUEST_WORKFLOW [RELEASE_WORKFLOW]]

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
WORKFLOW="${1:-${REPO_ROOT}/.github/workflows/pull-request-build.yml}"
RELEASE_WORKFLOW="${2:-${REPO_ROOT}/.github/workflows/build.yml}"
BY_HAND="github.event_name == 'workflow_dispatch'"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

jobs_of() { # workflow file
  awk '/^jobs:/ { in_jobs = 1; next } in_jobs && /^  [a-z][a-z0-9-]*:$/ { sub(/:$/, ""); sub(/^  /, ""); print }' "$1"
}

block_of() {
  awk -v job="  $1:" '$0 == job { found = 1; next } found && /^  [^ ]/ { exit } found { print }' "${WORKFLOW}"
}

# Whether a job runs on a pull request: not when it, or the job it needs, is only for a run started by hand.
runs_on_a_pull_request() {
  local block needed
  block="$(block_of "$1")"
  grep -qxF "    if: ${BY_HAND}" <<<"${block}" && return 1
  needed="$(sed -n 's/^    needs: \([a-z0-9-]*\)$/\1/p' <<<"${block}")"
  [[ -z "${needed}" ]] || runs_on_a_pull_request "${needed}"
}

count() {
  grep -cF -- "$1" <<<"$2" || true
}

checked=0
for job in $(jobs_of "${WORKFLOW}"); do
  runs_on_a_pull_request "${job}" || continue
  block="$(block_of "${job}")"
  checked=$((checked + 1))

  builds="$(count 'run: ./.github/scripts/buildkit-build.sh' "${block}")"
  for variable in PUSH_IMAGE CACHE_EXPORT; do
    off="$(count "${variable}: 'false'" "${block}")"
    by_hand="$(count "${variable}: \${{ ${BY_HAND} }}" "${block}")"
    [[ "$((off + by_hand))" == "${builds}" ]] || fail "${job}: a build on a pull request does not turn ${variable} off"
  done

  logins="$(count 'uses: docker/login-action@' "${block}")"
  guarded="$(awk -v guard="        if: ${BY_HAND}" '
    /^      - / { guard_seen = 0 }
    $0 == guard { guard_seen = 1 }
    /uses: docker\/login-action@/ && guard_seen { n++ }
    END { print n + 0 }' <<<"${block}")"
  [[ "${logins}" == "${guarded}" ]] || fail "${job}: logs in to Docker Hub on a pull request"

  if grep -qE 'docker (push|buildx imagetools create)' <<<"${block}"; then
    fail "${job}: pushes with docker on a pull request"
  fi
done

[[ "${checked}" -gt 0 ]] || fail 'found no job that runs on a pull request'
printf 'PASS: a pull request writes nothing to Docker Hub (%s jobs checked)\n' "${checked}"

for workflow in "${WORKFLOW}" "${RELEASE_WORKFLOW}"; do
  for job in build-jdk build-gatling-chain integration-tests; do
    grep -qxF "${job}" <<<"$(jobs_of "${workflow}")" || fail "${workflow##*/}: expected the job ${job} of the Gatling chain"
  done
done
printf 'PASS: both workflows build and test the Gatling chain\n'

grep -qxF '  workflow_dispatch:' "${WORKFLOW}" || fail 'expected the workflow to start by hand'
printf 'PASS: the workflow still starts by hand, and then pushes\n'

for workflow in "${WORKFLOW}" "${RELEASE_WORKFLOW}"; do
  if found="$(grep -nE 'galaxio-agent|agent[-_ ]runner|agent-java|BUILDKIT_CHECKSUM_ARM64' "${workflow}")"; then
    fail "${workflow##*/}: still names the former agent images: ${found%%$'\n'*}"
  fi
done
printf 'PASS: neither workflow names the former agent images\n'
