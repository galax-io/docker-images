#!/usr/bin/env bash

# Verifies the unified workflow contract:
# - pull-request-build.yml writes nothing to Docker Hub and passes no Docker Hub secrets
# - build.yml pushes images only on v* tags and serializes releases with concurrency
# - _build-images.yml uses GHCR cache, never galaxioteam/buildkit-cache, and guards Docker Hub login/push

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
PR_WORKFLOW="${REPO_ROOT}/.github/workflows/pull-request-build.yml"
BUILD_WORKFLOW="${REPO_ROOT}/.github/workflows/build.yml"
REUSABLE_WORKFLOW="${REPO_ROOT}/.github/workflows/_build-images.yml"
VERSIONS_ENV="${REPO_ROOT}/.github/versions.env"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

assert_contains() {
  local file="$1"
  local pattern="$2"
  local msg="$3"
  grep -qF -- "${pattern}" "${file}" || fail "${msg}"
}

assert_not_contains() {
  local file="$1"
  local pattern="$2"
  local msg="$3"
  if grep -qF -- "${pattern}" "${file}"; then
    fail "${msg}"
  fi
}

# 1. pull-request-build.yml contract
assert_contains "${PR_WORKFLOW}" "uses: ./.github/workflows/_build-images.yml" "pull-request-build.yml must call _build-images.yml"
assert_contains "${PR_WORKFLOW}" "push_images: false" "pull-request-build.yml must set push_images: false"
assert_contains "${PR_WORKFLOW}" "cache_export: false" "pull-request-build.yml must set cache_export: false"
assert_contains "${PR_WORKFLOW}" "packages: read" "pull-request-build.yml must grant packages: read"
assert_not_contains "${PR_WORKFLOW}" "packages: write" "pull-request-build.yml must not grant packages: write"
assert_not_contains "${PR_WORKFLOW}" "DOCKER_USERNAME" "pull-request-build.yml must not reference DOCKER_USERNAME"
assert_not_contains "${PR_WORKFLOW}" "DOCKER_PASSWORD" "pull-request-build.yml must not reference DOCKER_PASSWORD"
assert_not_contains "${PR_WORKFLOW}" "secrets: inherit" "pull-request-build.yml must not use secrets: inherit"
assert_not_contains "${PR_WORKFLOW}" "docker/login-action" "pull-request-build.yml must not log in to registries directly"
assert_contains "${PR_WORKFLOW}" "security-events: write" "pull-request-build.yml must grant security-events: write for Trivy SARIF"
assert_contains "${PR_WORKFLOW}" "script-tests:" "pull-request-build.yml must run hermetic script tests"
printf 'PASS: pull-request-build.yml writes nothing to Docker Hub and runs script-tests\n'

# 2. build.yml contract
assert_contains "${BUILD_WORKFLOW}" "uses: ./.github/workflows/_build-images.yml" "build.yml must call _build-images.yml"
assert_not_contains "${BUILD_WORKFLOW}" "workflow_dispatch" "build.yml must not expose workflow_dispatch"
assert_contains "${BUILD_WORKFLOW}" "needs.changelog.result == 'success'" "build.yml github-release must require changelog success"
assert_contains "${BUILD_WORKFLOW}" "push_images: \${{ startsWith(github.ref, 'refs/tags/') }}" "build.yml must push images only on refs/tags/*"
assert_contains "${BUILD_WORKFLOW}" "group: \${{ startsWith(github.ref, 'refs/tags/') && 'release'" "build.yml must serialize releases with group release"
assert_contains "${BUILD_WORKFLOW}" "cancel-in-progress: false" "build.yml must not cancel releases in progress"
assert_contains "${BUILD_WORKFLOW}" "packages: write" "build.yml must grant packages: write for GHCR cache export"
assert_contains "${BUILD_WORKFLOW}" "security-events: write" "build.yml must grant security-events: write for Trivy SARIF"
assert_contains "${BUILD_WORKFLOW}" "id-token: write" "build.yml must grant id-token: write for keyless cosign"
assert_contains "${BUILD_WORKFLOW}" "attestations: write" "build.yml must grant attestations: write for SLSA provenance"
assert_contains "${BUILD_WORKFLOW}" "secrets: inherit" "build.yml must use secrets: inherit for environment: production"
printf 'PASS: build.yml serializes releases and pushes images only on v* tags\n'

# 3. _build-images.yml must not declare permissions (callers own least privilege)
assert_not_contains "${REUSABLE_WORKFLOW}" "permissions:" "_build-images.yml must leave permissions to callers"
printf 'PASS: _build-images.yml leaves permissions to callers\n'

# 4. GHCR cache only (no Docker Hub buildkit-cache anywhere)
for f in "${PR_WORKFLOW}" "${BUILD_WORKFLOW}" "${REUSABLE_WORKFLOW}" "${VERSIONS_ENV}"; do
  assert_not_contains "${f}" "galaxioteam/buildkit-cache" "${f} must not reference galaxioteam/buildkit-cache"
done
assert_contains "${VERSIONS_ENV}" "CACHE_REPOSITORY=ghcr.io/" "versions.env must point CACHE_REPOSITORY to ghcr.io"
printf 'PASS: BuildKit cache uses GHCR instead of Docker Hub\n'

# 5. Every non-GHCR docker/login-action in _build-images.yml must be guarded by inputs.push_images
#    AND live in a job with `environment: production`.
bad_dockerhub_login="$(awk '
  function flush() {
    if (seen_login && !is_ghcr && ((!has_push_guard && !job_push_guard) || !has_prod_env)) bad++
    seen_login = 0; is_ghcr = 0; has_push_guard = 0
  }
  /^  [a-z][a-z0-9-]*:$/ { flush(); job_push_guard = 0; has_prod_env = 0 }
  /^    if: \$\{\{ (!cancelled\(\) && )?inputs\.push_images/ { job_push_guard = 1 }
  /^    environment: production$/ { has_prod_env = 1 }
  /^      - / { flush() }
  /^        if: \$\{\{ inputs\.push_images( &&| \}\})/ { has_push_guard = 1 }
  /uses: docker\/login-action@/ { seen_login = 1 }
  /registry: ghcr\.io/ { is_ghcr = 1 }
  END { flush(); print bad + 0 }
' "${REUSABLE_WORKFLOW}")"
[[ "${bad_dockerhub_login}" -eq 0 ]] || fail "_build-images.yml has an unguarded Docker Hub login or one outside environment: production"
printf 'PASS: every Docker Hub login in _build-images.yml is guarded by inputs.push_images and environment: production\n'

# 6. Load versions must filter comment/blank lines before writing to GITHUB_ENV
assert_not_contains "${REUSABLE_WORKFLOW}" "cat .github/versions.env" "_build-images.yml must filter comments/blank lines when loading versions.env into GITHUB_ENV"
assert_contains "${REUSABLE_WORKFLOW}" "grep -E '^[A-Z0-9_]+=' .github/versions.env >>\"\${GITHUB_ENV}\"" "_build-images.yml must load only KEY=VALUE lines from versions.env"
printf 'PASS: _build-images.yml filters comments when loading versions.env into GITHUB_ENV\n'

# 7. gatling-debug.Dockerfile must not switch to USER root in its final stage.
assert_not_contains "${REPO_ROOT}/gatling-debug.Dockerfile" "USER root" "gatling-debug.Dockerfile must not use USER root"
printf 'PASS: gatling-debug.Dockerfile has no USER root\n'

# 8. Removed agent images must not reappear in workflows.
for f in \
  "${REUSABLE_WORKFLOW}" \
  "${BUILD_WORKFLOW}" \
  "${PR_WORKFLOW}" \
  "${REPO_ROOT}/.github/workflows/security-scan.yml"; do
  assert_not_contains "${f}" "galaxio-agent-runner" "${f} must not reference galaxio-agent-runner"
  assert_not_contains "${f}" "galaxio-agent-builder" "${f} must not reference galaxio-agent-builder"
done
printf 'PASS: workflows contain no references to removed agent images\n'
