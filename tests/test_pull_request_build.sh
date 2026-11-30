#!/usr/bin/env bash

# A pull request writes nothing to Docker Hub: only a run of pull-request-build.yml started by hand pushes.

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
WORKFLOW="${1:-${REPO_ROOT}/.github/workflows/pull-request-build.yml}"
BY_HAND="github.event_name == 'workflow_dispatch'"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

jobs_of() {
  awk '/^jobs:/ { in_jobs = 1; next } in_jobs && /^  [a-z][a-z0-9-]*:$/ { sub(/:$/, ""); sub(/^  /, ""); print }' "${WORKFLOW}"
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
built=''
for job in $(jobs_of); do
  runs_on_a_pull_request "${job}" || continue
  block="$(block_of "${job}")"
  checked=$((checked + 1))
  built+="${block}"$'\n'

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

for image in galaxio-agent-runner galaxio-agent-builder; do
  grep -qxF "          DOCKERFILE_PATH: ${image}.Dockerfile" <<<"${built}" || fail "expected a pull request to build ${image}"
done
printf 'PASS: a pull request builds the agent runner and the agent builder\n'

grep -qxF '  workflow_dispatch:' "${WORKFLOW}" || fail 'expected the workflow to start by hand'
printf 'PASS: the workflow still starts by hand, and then pushes\n'
