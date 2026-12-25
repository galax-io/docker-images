#!/usr/bin/env bash

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
SCRIPT="${REPO_ROOT}/.github/scripts/detect-scope.sh"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

assert_eq() {
  local expected="$1"
  local actual="$2"
  local label="$3"
  [[ "${actual}" == "${expected}" ]] || fail "${label}: expected '${expected}', got '${actual}'"
}

get_out() {
  local file="$1"
  local key="$2"
  awk -F= -v k="${key}" '$1 == k { print substr($0, length(k) + 2); exit }' "${file}"
}

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT INT TERM

# Build an isolated git repo with realistic initial files and no global git config.
init_repo() {
  local dir="$1"
  mkdir -p "${dir}/.github/workflows" "${dir}/.github/scripts" "${dir}/.github/actions/setup-buildkit" \
    "${dir}/resources" "${dir}/tests/fixtures/sbt" "${dir}/tests/fixtures/maven" "${dir}/tests/fixtures/gradle"
  (
    cd "${dir}"
    GIT_CONFIG_GLOBAL=/dev/null git init -b main >/dev/null
    GIT_CONFIG_GLOBAL=/dev/null git config user.name "Test"
    GIT_CONFIG_GLOBAL=/dev/null git config user.email "test@example.com"
    cp "${REPO_ROOT}/.github/versions.env" .github/versions.env
    echo "docs" >README.md
    echo "workflow" >.github/workflows/build.yml
    echo "pr" >.github/workflows/pull-request-build.yml
    echo "reusable" >.github/workflows/_build-images.yml
    echo "buildkit" >.github/scripts/buildkit-build.sh
    echo "action" >.github/actions/setup-buildkit/action.yml
    echo "dockerignore" >.dockerignore
    echo "java" >java.Dockerfile
    echo "sbt" >gatling-sbt-builder.Dockerfile
    echo "maven" >gatling-maven-builder.Dockerfile
    echo "gradle" >gatling-gradle-builder.Dockerfile
    echo "runtime" >gatling-runtime.Dockerfile
    echo "debug" >gatling-debug.Dockerfile
    echo "warmup" >resources/sbt-warmup.sh
    echo "agent-java" >resources/agent-java.sh
    echo "runner" >galaxio-agent-runner.Dockerfile
    echo "builder" >galaxio-agent-builder.Dockerfile
    echo "smoke" >tests/test_runtime_smoke.sh
    echo "sim" >tests/run_gatling_simulation.sh
    echo "sbt-fix" >tests/fixtures/sbt/build.sbt
    echo "mvn-fix" >tests/fixtures/maven/pom.xml
    echo "grd-fix" >tests/fixtures/gradle/build.gradle
    GIT_CONFIG_GLOBAL=/dev/null git add -A
    GIT_CONFIG_GLOBAL=/dev/null git commit -m "init" >/dev/null
  )
}

commit_change() {
  local dir="$1"
  local msg="$2"
  shift 2
  (
    cd "${dir}"
    while [[ $# -gt 0 ]]; do
      local path="$1"
      local content="$2"
      shift 2
      mkdir -p "$(dirname "${path}")"
      printf '%s\n' "${content}" >"${path}"
    done
    GIT_CONFIG_GLOBAL=/dev/null git add -A
    GIT_CONFIG_GLOBAL=/dev/null git commit -m "${msg}" >/dev/null
  )
}

run_detect() {
  local dir="$1"
  local out_file="$2"
  shift 2
  : >"${out_file}"
  (
    cd "${dir}"
    GIT_CONFIG_GLOBAL=/dev/null env "$@" GITHUB_OUTPUT="${out_file}" bash "${SCRIPT}" >/dev/null
  )
}

head_sha() {
  GIT_CONFIG_GLOBAL=/dev/null git -C "$1" rev-parse HEAD
}

assert_scope() {
  local out="$1"
  local label="$2"
  local jdk="$3"
  local tools="$4"
  local any="$5"
  local runner="$6"
  local builder="$7"
  assert_eq "${jdk}" "$(get_out "${out}" jdk)" "${label}: jdk"
  assert_eq "${tools}" "$(get_out "${out}" gatling_tools)" "${label}: gatling_tools"
  assert_eq "${any}" "$(get_out "${out}" gatling_any)" "${label}: gatling_any"
  assert_eq "${runner}" "$(get_out "${out}" agent_runner)" "${label}: agent_runner"
  assert_eq "${builder}" "$(get_out "${out}" agent_builder)" "${label}: agent_builder"
}

out="${tmpdir}/out"

# 1. Docs / build.yml / pull-request-build.yml changes skip all image builds.
repo="${tmpdir}/r1"
init_repo "${repo}"
base="$(head_sha "${repo}")"
commit_change "${repo}" "docs and caller workflow" \
  README.md "updated" \
  .github/workflows/build.yml "updated" \
  .github/workflows/pull-request-build.yml "updated"
head="$(head_sha "${repo}")"
run_detect "${repo}" "${out}" MODE=main BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "docs+caller main" false '[]' false false false
run_detect "${repo}" "${out}" MODE=pr BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "docs+caller pr" false '[]' false false false
printf 'PASS: docs and caller workflow changes skip all image builds\n'

# 2. gatling-sbt-builder.Dockerfile only -> only sbt (resolves base_jdk_version from tag).
repo="${tmpdir}/r2"
init_repo "${repo}"
GIT_CONFIG_GLOBAL=/dev/null git -C "${repo}" tag v0.7.0
base="$(head_sha "${repo}")"
commit_change "${repo}" "sbt only" gatling-sbt-builder.Dockerfile "sbt v2"
head="$(head_sha "${repo}")"
run_detect "${repo}" "${out}" MODE=pr BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "sbt only pr" false '["sbt"]' true false false
assert_eq "0.7.0" "$(get_out "${out}" base_jdk_version)" "sbt only pr: base_jdk_version"
run_detect "${repo}" "${out}" MODE=main BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "sbt only main" false '["sbt"]' true false false
assert_eq "0.7.0" "$(get_out "${out}" base_jdk_version)" "sbt only main: base_jdk_version"
printf 'PASS: gatling-sbt-builder.Dockerfile triggers only sbt and resolves base_jdk_version\n'

# 3. gatling-maven-builder.Dockerfile only -> only maven.
base="${head}"
commit_change "${repo}" "maven only" gatling-maven-builder.Dockerfile "maven v2"
head="$(head_sha "${repo}")"
run_detect "${repo}" "${out}" MODE=main BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "maven only" false '["maven"]' true false false
printf 'PASS: gatling-maven-builder.Dockerfile triggers only maven\n'

# 4. gatling-gradle-builder.Dockerfile only -> only gradle.
base="${head}"
commit_change "${repo}" "gradle only" gatling-gradle-builder.Dockerfile "gradle v2"
head="$(head_sha "${repo}")"
run_detect "${repo}" "${out}" MODE=main BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "gradle only" false '["gradle"]' true false false
printf 'PASS: gatling-gradle-builder.Dockerfile triggers only gradle\n'

# 5. java.Dockerfile -> jdk + all 3 gatling tools, not agent_runner.
base="${head}"
commit_change "${repo}" "java" java.Dockerfile "java v2"
head="$(head_sha "${repo}")"
run_detect "${repo}" "${out}" MODE=main BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "java only" true '["sbt","maven","gradle"]' true false false
printf 'PASS: java.Dockerfile triggers jdk and all gatling tools\n'

# 6. gatling-runtime.Dockerfile -> all 3 gatling tools, not jdk (after java.Dockerfile is released in v0.8.0).
GIT_CONFIG_GLOBAL=/dev/null git -C "${repo}" tag v0.8.0
base="${head}"
commit_change "${repo}" "runtime" gatling-runtime.Dockerfile "runtime v2"
head="$(head_sha "${repo}")"
run_detect "${repo}" "${out}" MODE=pr BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "runtime only" false '["sbt","maven","gradle"]' true false false
assert_eq "0.8.0" "$(get_out "${out}" base_jdk_version)" "runtime only: base_jdk_version"
printf 'PASS: gatling-runtime.Dockerfile triggers all gatling tools without jdk\n'

# 7. galaxio-agent-builder.Dockerfile -> agent_builder only on PR, nothing on main/tag.
base="${head}"
commit_change "${repo}" "agent builder" galaxio-agent-builder.Dockerfile "builder v2"
head="$(head_sha "${repo}")"
run_detect "${repo}" "${out}" MODE=pr BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "agent-builder pr" false '[]' false false true
run_detect "${repo}" "${out}" MODE=main BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "agent-builder main" false '[]' false false false
printf 'PASS: galaxio-agent-builder.Dockerfile triggers agent_builder only on PR\n'

# 8. .github/versions.env changing SBT_VERSION -> sbt only; BUILDKIT_VERSION -> all scopes.
base="${head}"
(
  cd "${repo}"
  sed 's/^SBT_VERSION=.*/SBT_VERSION=1.11.4/' .github/versions.env >.github/versions.env.tmp
  mv .github/versions.env.tmp .github/versions.env
  GIT_CONFIG_GLOBAL=/dev/null git add .github/versions.env
  GIT_CONFIG_GLOBAL=/dev/null git commit -m "bump sbt" >/dev/null
)
head="$(head_sha "${repo}")"
run_detect "${repo}" "${out}" MODE=pr BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "versions.env SBT_VERSION" false '["sbt"]' true false false

base="${head}"
(
  cd "${repo}"
  sed 's/^SCALA_VERSION=.*/SCALA_VERSION=2.13.19/' .github/versions.env >.github/versions.env.tmp
  mv .github/versions.env.tmp .github/versions.env
  GIT_CONFIG_GLOBAL=/dev/null git add .github/versions.env
  GIT_CONFIG_GLOBAL=/dev/null git commit -m "bump scala" >/dev/null
)
head="$(head_sha "${repo}")"
run_detect "${repo}" "${out}" MODE=pr BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "versions.env SCALA_VERSION" false '["sbt"]' true false false

base="${head}"
(
  cd "${repo}"
  sed 's/^BUILDKIT_VERSION=.*/BUILDKIT_VERSION=v0.31.0/' .github/versions.env >.github/versions.env.tmp
  mv .github/versions.env.tmp .github/versions.env
  GIT_CONFIG_GLOBAL=/dev/null git add .github/versions.env
  GIT_CONFIG_GLOBAL=/dev/null git commit -m "bump buildkit" >/dev/null
)
head="$(head_sha "${repo}")"
run_detect "${repo}" "${out}" MODE=pr BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "versions.env BUILDKIT_VERSION" true '["sbt","maven","gradle"]' true true true
run_detect "${repo}" "${out}" MODE=main BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "versions.env BUILDKIT_VERSION main" true '["sbt","maven","gradle"]' true true false
printf 'PASS: .github/versions.env scopes per changed key\n'

# 9. Multi-tag history:
#   v0.7.0 (legacy: no detect-scope.sh)
#   v0.8.0 (detect-scope.sh added, only agent-runner changed) -> agent_runner only
#   v0.9.0 (only gatling-sbt-builder changed) -> sbt only, base_jdk_version=0.7.0
#   v0.10.0 (java.Dockerfile changed) -> jdk + all gatling
#   v0.11.0 (only gatling-sbt-builder changed) -> sbt only, base_jdk_version=0.10.0
#   v0.12.0 (docs only) -> all false
tags_repo="${tmpdir}/tags"
init_repo "${tags_repo}"
GIT_CONFIG_GLOBAL=/dev/null git -C "${tags_repo}" tag v0.7.0

commit_change "${tags_repo}" "agent runner + detect-scope" \
  .github/scripts/detect-scope.sh "#!/usr/bin/env bash" \
  galaxio-agent-runner.Dockerfile "runner v2"
GIT_CONFIG_GLOBAL=/dev/null git -C "${tags_repo}" tag v0.8.0
run_detect "${tags_repo}" "${out}" MODE=tag CURRENT_TAG=v0.8.0
assert_scope "${out}" "tag v0.8.0" false '[]' false true false
assert_eq "v0.7.0" "$(get_out "${out}" last_tag)" "v0.8.0 last_tag"
assert_eq "v0.8.0" "$(get_out "${out}" release_tag)" "v0.8.0 release_tag"
assert_eq "0.8.0" "$(get_out "${out}" release_version)" "v0.8.0 release_version"

commit_change "${tags_repo}" "sbt only release" gatling-sbt-builder.Dockerfile "sbt v2"
GIT_CONFIG_GLOBAL=/dev/null git -C "${tags_repo}" tag v0.9.0
run_detect "${tags_repo}" "${out}" MODE=tag CURRENT_TAG=v0.9.0
assert_scope "${out}" "tag v0.9.0" false '["sbt"]' true false false
assert_eq "0.7.0" "$(get_out "${out}" base_jdk_version)" "v0.9.0 base_jdk_version"

commit_change "${tags_repo}" "java release" java.Dockerfile "java v2"
GIT_CONFIG_GLOBAL=/dev/null git -C "${tags_repo}" tag v0.10.0
run_detect "${tags_repo}" "${out}" MODE=tag CURRENT_TAG=v0.10.0
assert_scope "${out}" "tag v0.10.0" true '["sbt","maven","gradle"]' true false false

commit_change "${tags_repo}" "sbt only after java" gatling-sbt-builder.Dockerfile "sbt v3"
GIT_CONFIG_GLOBAL=/dev/null git -C "${tags_repo}" tag v0.11.0
run_detect "${tags_repo}" "${out}" MODE=tag CURRENT_TAG=v0.11.0
assert_scope "${out}" "tag v0.11.0" false '["sbt"]' true false false
assert_eq "0.10.0" "$(get_out "${out}" base_jdk_version)" "v0.11.0 base_jdk_version"

commit_change "${tags_repo}" "docs only tag" README.md "readme v2"
GIT_CONFIG_GLOBAL=/dev/null git -C "${tags_repo}" tag v0.12.0
run_detect "${tags_repo}" "${out}" MODE=tag CURRENT_TAG=v0.12.0
assert_scope "${out}" "tag v0.12.0" false '[]' false false false
printf 'PASS: multi-tag release scoping and base_jdk_version resolution\n'

# 10. dispatch mode and PR targeting release/* build everything.
run_detect "${tags_repo}" "${out}" MODE=dispatch
assert_scope "${out}" "dispatch" true '["sbt","maven","gradle"]' true true true
run_detect "${tags_repo}" "${out}" MODE=pr BASE_REF=release/1.0
assert_scope "${out}" "pr release/*" true '["sbt","maven","gradle"]' true true true
printf 'PASS: dispatch and PR targeting release/* enable all scopes\n'

# 11. No v* tags yet when only gatling-sbt-builder changed -> fails open with jdk=true.
notag_repo="${tmpdir}/notag"
init_repo "${notag_repo}"
base="$(head_sha "${notag_repo}")"
commit_change "${notag_repo}" "sbt no tags" gatling-sbt-builder.Dockerfile "sbt v2"
head="$(head_sha "${notag_repo}")"
run_detect "${notag_repo}" "${out}" MODE=main BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "no tags fail-open jdk" true '["sbt"]' true false false
printf 'PASS: missing base-jdk tag fails open by building jdk\n'

# 12. Invalid BASE_SHA on main fails open.
run_detect "${notag_repo}" "${out}" MODE=main BASE_SHA="0000000000000000000000000000000000000000" HEAD_SHA="${head}"
assert_scope "${out}" "zero BASE_SHA fail-open" true '["sbt","maven","gradle"]' true true false
printf 'PASS: invalid BASE_SHA fails open safely\n'

# 13. Unreleased java.Dockerfile change on main forces jdk=true on a later sbt-only PR/main push.
unrel_repo="${tmpdir}/unrel"
init_repo "${unrel_repo}"
GIT_CONFIG_GLOBAL=/dev/null git -C "${unrel_repo}" tag v0.7.0
commit_change "${unrel_repo}" "unreleased java change" java.Dockerfile "java v2"
base="$(head_sha "${unrel_repo}")"
commit_change "${unrel_repo}" "sbt only after unreleased java" gatling-sbt-builder.Dockerfile "sbt v2"
head="$(head_sha "${unrel_repo}")"
run_detect "${unrel_repo}" "${out}" MODE=pr BASE_SHA="${base}" HEAD_SHA="${head}"
assert_scope "${out}" "unreleased java on main" true '["sbt"]' true false false
assert_eq "" "$(get_out "${out}" base_jdk_version)" "unreleased java clears base_jdk_version"
printf 'PASS: unreleased java.Dockerfile change since last tag forces jdk=true\n'

# 14. Backport tag branched from v0.10.0 when v0.11.0 exists on main diffs v0.10.0..v0.10.1.
bp_repo="${tmpdir}/bp"
init_repo "${bp_repo}"
commit_change "${bp_repo}" "enable detect-scope" .github/scripts/detect-scope.sh "#!/usr/bin/env bash"
GIT_CONFIG_GLOBAL=/dev/null git -C "${bp_repo}" tag v0.10.0
commit_change "${bp_repo}" "maven on main" gatling-maven-builder.Dockerfile "maven v2"
GIT_CONFIG_GLOBAL=/dev/null git -C "${bp_repo}" tag v0.11.0
(
  cd "${bp_repo}"
  GIT_CONFIG_GLOBAL=/dev/null git checkout -b release/0.10 v0.10.0 >/dev/null 2>&1
)
commit_change "${bp_repo}" "gradle backport" gatling-gradle-builder.Dockerfile "gradle v2"
GIT_CONFIG_GLOBAL=/dev/null git -C "${bp_repo}" tag v0.10.1
run_detect "${bp_repo}" "${out}" MODE=tag CURRENT_TAG=v0.10.1
assert_eq "v0.10.0" "$(get_out "${out}" last_tag)" "backport v0.10.1 last_tag"
assert_scope "${out}" "backport v0.10.1" false '["gradle"]' true false false
assert_eq "0.10.0" "$(get_out "${out}" base_jdk_version)" "backport v0.10.1 base_jdk_version"
printf 'PASS: backport tag diffs against its ancestor tag, not newer unrelated tags\n'

# 15. Security gates, image budgets, verify-image, and trivyignore trigger all scopes.
for path in \
  .github/scripts/verify-image.sh \
  .github/actions/scan-image/action.yml \
  .github/actions/sign-and-attest/action.yml \
  .github/image-budgets.env \
  .trivyignore.yaml; do
  sec_repo="${tmpdir}/sec-$(printf '%s' "${path}" | tr '/.' '__')"
  init_repo "${sec_repo}"
  base="$(head_sha "${sec_repo}")"
  commit_change "${sec_repo}" "change ${path}" "${path}" "updated"
  head="$(head_sha "${sec_repo}")"
  run_detect "${sec_repo}" "${out}" MODE=pr BASE_SHA="${base}" HEAD_SHA="${head}"
  assert_scope "${out}" "security path ${path}" true '["sbt","maven","gradle"]' true true true
done
printf 'PASS: security actions, verify-image.sh, image-budgets.env, and .trivyignore.yaml trigger all scopes\n'
