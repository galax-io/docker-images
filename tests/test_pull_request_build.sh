#!/usr/bin/env bash

# Verifies the unified workflow contract:
# - pull-request-build.yml writes nothing to Docker Hub and passes no Docker Hub secrets
# - build.yml pushes images only on v* tags and serializes releases with concurrency
# - _build-images.yml uses GHCR cache, never galaxioteam/buildkit-cache, and guards Docker Hub login/push
# - _build-images.yml builds, tests and publishes the Gatling chain, and nothing names the removed agent images
# - gatling-runtime.Dockerfile CMD hint runs cleanly without -c and shows sbt, mvn and gradle examples
# - gatling-debug.Dockerfile copies /debug-root/usr/ as root, collects git-remote-http libs, omits curl, and verifies templates, ownership and helpers
# - _build-images.yml and README.md cover linux/amd64 and linux/arm64 for every tool (sbt, maven, gradle)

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

job_of() { # job
  awk -v job="  $1:" '$0 == job { found = 1; print; next } found && /^  [^ #]/ { exit } found { print }' "${REUSABLE_WORKFLOW}"
}

assert_job_has() { # job, text
  grep -qF -- "$2" <<<"$(job_of "$1")" || fail "_build-images.yml: expected '$2' in the job $1 of the Gatling chain"
}

assert_job_lacks() { # job, text, msg
  if grep -qF -- "$2" <<<"$(job_of "$1")"; then
    fail "$3"
  fi
}

for job in build-jdk build-gatling-chain publish-jdk publish-gatling-chain; do
  assert_job_has "${job}" "  ${job}:"
  assert_job_has "${job}" "java-version: ['17', '21']"
done
assert_job_has build-gatling-chain "run: tests/test_runtime_smoke.sh"
assert_job_has build-gatling-chain "run: tests/run_gatling_simulation.sh"
# shellcheck disable=SC2016 # the text of the workflow, not an expansion
release_tags='"${JAVA_VERSION}-${RELEASE_VERSION}"$'"'\\n'"'"${JAVA_VERSION}-${RELEASE_TAG}"'
assert_job_has publish-jdk 'IMAGE_NAME="galaxioteam/base-jdk"'
assert_job_has publish-jdk "IMAGE_TAGS=${release_tags}"
assert_job_has publish-gatling-chain "image_tags=${release_tags}"
for role in builder runtime debug; do
  # shellcheck disable=SC2016 # the text of the workflow, not an expansion
  assert_job_has publish-gatling-chain 'IMAGE_NAME="galaxioteam/gatling-${TOOL}-'"${role}"'"'
done
printf 'PASS: _build-images.yml builds, tests and publishes the Gatling chain\n'

AGENT_IMAGES='agent[-_](runner|builder)'
for f in "${REPO_ROOT}"/.github/workflows/*.yml "${REPO_ROOT}"/.github/actions/*/action.yml; do
  if found="$(grep -nE "galaxio-agent|agent-java|${AGENT_IMAGES}" "${f}")"; then
    fail "${f#"${REPO_ROOT}/"} must not name the removed agent images: ${found%%$'\n'*}"
  fi
done
printf 'PASS: no workflow names the removed agent images\n'

rc=0
found="$(git -C "${REPO_ROOT}" grep -nE "${AGENT_IMAGES}")" || rc=$?
case "${rc}" in
  0) fail "the repository must not name the removed agent images: ${found%%$'\n'*}" ;;
  1) ;;
  *) fail "git grep did not run in ${REPO_ROOT} (exit code ${rc})" ;;
esac
printf 'PASS: nothing in the repository names the removed agent images\n'

runtime_cmd_json="$(awk '/^CMD \[/{sub(/^CMD /,""); print; exit}' "${REPO_ROOT}/gatling-runtime.Dockerfile")"
[[ -n "${runtime_cmd_json}" ]] || fail "gatling-runtime.Dockerfile must declare a JSON-array CMD"
runtime_cmd="$(jq -er '.[0]' <<<"${runtime_cmd_json}")"
runtime_cmd_out="$(/bin/bash -c "${runtime_cmd}")" || fail "gatling-runtime.Dockerfile CMD must exit 0"
[[ -n "${runtime_cmd_out}" ]] || fail "gatling-runtime.Dockerfile CMD must print a usage hint"
[[ "${runtime_cmd_out}" != *" -c "* ]] || fail "gatling-runtime.Dockerfile CMD hint must not pass redundant -c"
for tool_hint in "sbt" "mvn" "gradle"; do
  [[ "${runtime_cmd_out}" == *"${tool_hint}"* ]] || fail "gatling-runtime.Dockerfile CMD hint must mention ${tool_hint}"
done
printf 'PASS: gatling-runtime.Dockerfile CMD runs cleanly without -c and mentions sbt, mvn, gradle\n'

assert_not_contains "${REPO_ROOT}/gatling-debug.Dockerfile" "--chown" "gatling-debug.Dockerfile must keep system binaries root-owned"
assert_contains "${REPO_ROOT}/gatling-debug.Dockerfile" "cp -a /usr/share/git-core /debug-root/usr/share/git-core" "gatling-debug.Dockerfile must stage /usr/share/git-core"
assert_contains "${REPO_ROOT}/gatling-debug.Dockerfile" "COPY --from=debug-tools --link /debug-root/usr/ /usr/" "gatling-debug.Dockerfile must copy the full /debug-root/usr/ tree"
assert_contains "${REPO_ROOT}/gatling-debug.Dockerfile" "git-remote-http" "gatling-debug.Dockerfile must collect shared libraries for git-remote-http"
assert_contains "${REPO_ROOT}/gatling-debug.Dockerfile" "git-remote-https" "gatling-debug.Dockerfile must verify git-remote-https"
assert_contains "${REPO_ROOT}/gatling-debug.Dockerfile" "stat -c '%u:%g'" "gatling-debug.Dockerfile must verify root ownership in the final image"
assert_contains "${REPO_ROOT}/gatling-debug.Dockerfile" "/usr/share/git-core/templates" "gatling-debug.Dockerfile must verify /usr/share/git-core/templates"
debug_tools_stage="$(awk '/AS debug-tools$/{flag=1} /^FROM \$\{RUNTIME_REF\}/{flag=0} flag' "${REPO_ROOT}/gatling-debug.Dockerfile")"
if grep -qF -- "curl" <<<"${debug_tools_stage}"; then
  fail "gatling-debug.Dockerfile debug-tools stage must not install or copy curl"
fi
printf 'PASS: gatling-debug.Dockerfile copies full /usr tree as root, collects git-remote-http libs, omits curl, and verifies runtime contracts\n'

assert_contains "${REUSABLE_WORKFLOW}" "PUBLISH_PLATFORMS: linux/amd64,linux/arm64" "_build-images.yml must define PUBLISH_PLATFORMS: linux/amd64,linux/arm64"
assert_job_has build-gatling-chain "arch: [amd64, arm64]"
assert_job_has build-gatling-chain "matrix.tool == fromJson(inputs.gatling_tools)[0]"
assert_job_lacks build-gatling-chain "!inputs.cache_export && matrix.tool == 'sbt'" "_build-images.yml: build-gatling-chain must not restrict local base-jdk verification to sbt"
bad_exclude="$(awk '
  /^        exclude:/ { in_exclude = 1; next }
  in_exclude && /^      [^ ]/ { in_exclude = 0 }
  in_exclude && /^        [^ -]/ { in_exclude = 0 }
  in_exclude && /(arm64|maven|gradle)/ { bad++ }
  END { print bad + 0 }
' <<<"$(job_of build-gatling-chain)")"
[[ "${bad_exclude}" -eq 0 ]] || fail "_build-images.yml: build-gatling-chain must not exclude maven, gradle, or arm64"
assert_job_has publish-jdk 'export PLATFORMS="${PUBLISH_PLATFORMS}"'
assert_job_has publish-gatling-chain 'export PLATFORMS="${PUBLISH_PLATFORMS}"'
assert_job_lacks publish-gatling-chain "matrix.tool == 'sbt'" "_build-images.yml: publish-gatling-chain must not restrict QEMU setup to sbt"
assert_job_lacks publish-gatling-chain 'TOOL}" == "sbt"' "_build-images.yml: publish-gatling-chain must not restrict PLATFORMS to sbt"
qemu_step_state="$(awk '
  function flush() {
    if (seen_qemu) {
      found = 1
      if (has_if) guarded++
    }
    seen_qemu = 0; has_if = 0
  }
  /^      - / { flush() }
  /uses: docker\/setup-qemu-action@/ { seen_qemu = 1 }
  /^        if:/ { has_if = 1 }
  END { flush(); printf "%d %d\n", found + 0, guarded + 0 }
' <<<"$(job_of publish-gatling-chain)")"
[[ "${qemu_step_state}" == "1 0" ]] || fail "_build-images.yml: publish-gatling-chain must run docker/setup-qemu-action unconditionally (got found/guarded: ${qemu_step_state})"
for warmup_stage in warmup-maven-17 warmup-maven-21 warmup-maven warmup-gradle-17 warmup-gradle-21 warmup-gradle warmup-sbt; do
  grep -qE "^FROM --platform=\\\$BUILDPLATFORM .* AS ${warmup_stage}\$" "${REPO_ROOT}/gatling-builder.Dockerfile" || fail "gatling-builder.Dockerfile: ${warmup_stage} must run on --platform=\$BUILDPLATFORM"
done
assert_contains "${REPO_ROOT}/resources/gradle-warmup.sh" 'rm -rf "${gradle_user_home}/daemon" "${gradle_user_home}/native"' "resources/gradle-warmup.sh must remove native caches before copying to target platform"
if grep -nE '^\| `galaxioteam/.*\| `linux/amd64` \|$' "${REPO_ROOT}/README.md"; then
  fail "README.md catalog must list linux/arm64 alongside linux/amd64 for every published image"
fi
printf 'PASS: _build-images.yml, gatling-builder.Dockerfile, gradle-warmup.sh, and README.md cover linux/amd64 and linux/arm64 for sbt, maven, and gradle\n'
