#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

# Classify changed repository paths into per-image build scopes for GitHub Actions.
#
# Inputs (environment variables):
#   MODE         pr | main | tag | dispatch (required)
#   BASE_SHA     diff base commit (pr, main)
#   HEAD_SHA     diff head commit (pr, main; defaults to HEAD)
#   CURRENT_TAG  current v* tag name (tag)
#   BASE_REF     pull request target branch name (pr)
#   GITHUB_OUTPUT optional file to append key=value outputs to
#
# Outputs (stdout, and appended to GITHUB_OUTPUT when set):
#   jdk, gatling_tools (JSON array), gatling_any, agent_runner, agent_builder,
#   last_tag, release_tag, release_version, base_jdk_version

MODE="${MODE:-}"
BASE_SHA="${BASE_SHA:-}"
HEAD_SHA="${HEAD_SHA:-HEAD}"
CURRENT_TAG="${CURRENT_TAG:-}"
BASE_REF="${BASE_REF:-}"

case "${MODE}" in
  pr | main | tag | dispatch) ;;
  *)
    echo "detect-scope: MODE must be one of pr, main, tag, dispatch (got '${MODE}')" >&2
    exit 1
    ;;
esac

allow_agent_builder="false"
if [[ "${MODE}" == "pr" || "${MODE}" == "dispatch" ]]; then
  allow_agent_builder="true"
fi

jdk="false"
sbt="false"
maven="false"
gradle="false"
agent_runner="false"
agent_builder="false"
last_tag=""
release_tag=""
release_version=""
base_jdk_version=""

enable_all() {
  local include_builder="$1"
  jdk="true"
  sbt="true"
  maven="true"
  gradle="true"
  agent_runner="true"
  if [[ "${include_builder}" == "true" ]]; then
    agent_builder="true"
  fi
}

enable_gatling_all() {
  sbt="true"
  maven="true"
  gradle="true"
}

is_zero_sha() {
  [[ -z "$1" || "$1" == "0000000000000000000000000000000000000000" ]]
}

valid_commit() {
  ! is_zero_sha "$1" && git cat-file -e "${1}^{commit}" 2>/dev/null
}

# Sets scope variables based on git diff between $1 and $2.
# Uses caller variables: jdk, sbt, maven, gradle, agent_runner, agent_builder.
apply_versions_env_diff() {
  local base="$1"
  local head="$2"
  local include_builder="$3"
  local line key diff_out="" rc=0

  diff_out="$(git diff -U0 --no-renames "${base}" "${head}" -- .github/versions.env)" || rc=$?
  if [[ "${rc}" -ne 0 ]]; then
    echo "::warning::git diff exited ${rc} for .github/versions.env (${base}..${head}); failing open" >&2
    enable_all "${include_builder}"
    return 0
  fi

  while IFS= read -r line; do
    case "${line}" in
      "diff --git "* | "index "* | "new file mode "* | "deleted file mode "* | \
        +++* | ---* | @@* | "" | " "* | "+#"* | "-#"*) continue ;;
      +[A-Z0-9_]*=* | -[A-Z0-9_]*=*)
        key="${line#?}"
        key="${key%%=*}"
        case "${key}" in
          BUILDKIT_* | CACHE_REPOSITORY)
            enable_all "${include_builder}"
            ;;
          GALAXIO_CLI_*)
            jdk="true"
            enable_gatling_all
            ;;
          GATLING_VERSION)
            enable_gatling_all
            ;;
          SBT_VERSION | SCALA_VERSION | SCALA_CHECKSUM | GATLING_SBT_VERSION | PICATINNY_VERSION)
            sbt="true"
            ;;
          MAVEN_VERSION)
            maven="true"
            ;;
          GRADLE_VERSION)
            gradle="true"
            ;;
          *)
            enable_all "${include_builder}"
            ;;
        esac
        ;;
      + | -) continue ;;
      *)
        enable_all "${include_builder}"
        ;;
    esac
  done <<<"${diff_out}"
}

# Evaluates whether diff $1..$2 touches each scope.
eval_diff() {
  local base="$1"
  local head="$2"
  local include_builder="$3"
  local rc=0
  local files=""
  local path

  files="$(git diff --name-only --no-renames "${base}" "${head}")" || rc=$?
  if [[ "${rc}" -ne 0 ]]; then
    echo "::warning::git diff exited ${rc} for ${base}..${head}; failing open" >&2
    enable_all "${include_builder}"
    return 0
  fi

  while IFS= read -r path; do
    [[ -n "${path}" ]] || continue
    case "${path}" in
      .dockerignore | \
        .github/scripts/buildkit-build.sh | \
        .github/scripts/verify-image.sh | \
        .github/actions/setup-buildkit/* | \
        .github/actions/scan-image/* | \
        .github/actions/sign-and-attest/* | \
        .github/image-budgets.env | \
        .trivyignore.yaml | \
        .github/workflows/_build-images.yml)
        enable_all "${include_builder}"
        ;;
      .github/versions.env)
        apply_versions_env_diff "${base}" "${head}" "${include_builder}"
        ;;
      java.Dockerfile)
        jdk="true"
        enable_gatling_all
        ;;
      gatling-sbt-builder.Dockerfile | resources/sbt-warmup.sh | tests/fixtures/sbt/*)
        sbt="true"
        ;;
      gatling-maven-builder.Dockerfile | tests/fixtures/maven/*)
        maven="true"
        ;;
      gatling-gradle-builder.Dockerfile | tests/fixtures/gradle/*)
        gradle="true"
        ;;
      gatling-runtime.Dockerfile | gatling-debug.Dockerfile | tests/test_runtime_smoke.sh | tests/run_gatling_simulation.sh)
        enable_gatling_all
        ;;
      galaxio-agent-runner.Dockerfile)
        agent_runner="true"
        if [[ "${include_builder}" == "true" ]]; then
          agent_builder="true"
        fi
        ;;
      galaxio-agent-builder.Dockerfile | resources/agent-java.sh)
        if [[ "${include_builder}" == "true" ]]; then
          agent_builder="true"
        fi
        ;;
    esac
  done <<<"${files}"
}

# Finds the newest v* tag merged into target_ref (excluding CURRENT_TAG) that published base-jdk.
find_base_jdk_tag() {
  local target_ref="${1:-}"
  local tags=()
  local tag_list=""
  local t i prev
  local saved_jdk="${jdk}"
  local saved_sbt="${sbt}"
  local saved_maven="${maven}"
  local saved_gradle="${gradle}"
  local saved_runner="${agent_runner}"
  local saved_builder="${agent_builder}"

  if [[ -n "${target_ref}" ]] && valid_commit "${target_ref}"; then
    tag_list="$(git -c versionsort.suffix=- tag --merged "${target_ref}" --sort=-version:refname --list 'v*')"
  else
    tag_list="$(git -c versionsort.suffix=- tag --sort=-version:refname --list 'v*')"
  fi

  while IFS= read -r t; do
    [[ -n "${t}" ]] || continue
    [[ "${t}" == "${CURRENT_TAG}" ]] && continue
    tags+=("${t}")
  done <<<"${tag_list}"

  local result=""
  for ((i = 0; i < ${#tags[@]}; i++)); do
    t="${tags[i]}"
    # Tags created before detect-scope.sh existed were full releases that published base-jdk.
    if ! git cat-file -e "${t}:.github/scripts/detect-scope.sh" 2>/dev/null; then
      result="${t}"
      break
    fi
    if ((i + 1 >= ${#tags[@]})); then
      result="${t}"
      break
    fi
    prev="${tags[i + 1]}"
    jdk="false"
    sbt="false"
    maven="false"
    gradle="false"
    agent_runner="false"
    agent_builder="false"
    eval_diff "${prev}" "${t}" "false"
    if [[ "${jdk}" == "true" ]]; then
      result="${t}"
      break
    fi
  done

  jdk="${saved_jdk}"
  sbt="${saved_sbt}"
  maven="${saved_maven}"
  gradle="${saved_gradle}"
  agent_runner="${saved_runner}"
  agent_builder="${saved_builder}"

  printf '%s' "${result}"
}

# Returns 0 if base-jdk inputs changed between $1 and $2.
jdk_changed_since() {
  local base="$1"
  local head="$2"
  local saved_jdk="${jdk}"
  local saved_sbt="${sbt}"
  local saved_maven="${maven}"
  local saved_gradle="${gradle}"
  local saved_runner="${agent_runner}"
  local saved_builder="${agent_builder}"
  local changed=1

  jdk="false"
  sbt="false"
  maven="false"
  gradle="false"
  agent_runner="false"
  agent_builder="false"
  eval_diff "${base}" "${head}" "false"
  if [[ "${jdk}" == "true" ]]; then
    changed=0
  fi

  jdk="${saved_jdk}"
  sbt="${saved_sbt}"
  maven="${saved_maven}"
  gradle="${saved_gradle}"
  agent_runner="${saved_runner}"
  agent_builder="${saved_builder}"

  return "${changed}"
}

if [[ "${MODE}" == "tag" ]]; then
  if [[ -z "${CURRENT_TAG}" ]]; then
    echo "detect-scope: CURRENT_TAG is required when MODE=tag" >&2
    exit 1
  fi
  release_tag="${CURRENT_TAG}"
  release_version="${CURRENT_TAG#v}"
  if valid_commit "${CURRENT_TAG}"; then
    last_tag="$(git -c versionsort.suffix=- tag --merged "${CURRENT_TAG}" --sort=-version:refname --list 'v*' | grep -Fxv "${CURRENT_TAG}" | head -n 1 || true)"
  else
    last_tag=""
  fi
  if [[ -z "${last_tag}" ]] || ! valid_commit "${last_tag}" || ! valid_commit "${CURRENT_TAG}"; then
    enable_all "false"
  else
    eval_diff "${last_tag}" "${CURRENT_TAG}" "false"
  fi
elif [[ "${MODE}" == "dispatch" ]] || [[ "${MODE}" == "pr" && "${BASE_REF}" == release/* ]]; then
  enable_all "true"
else
  if ! valid_commit "${BASE_SHA}" || ! valid_commit "${HEAD_SHA}"; then
    enable_all "${allow_agent_builder}"
  else
    eval_diff "${BASE_SHA}" "${HEAD_SHA}" "${allow_agent_builder}"
  fi
fi

tools=()
[[ "${sbt}" == "true" ]] && tools+=('"sbt"')
[[ "${maven}" == "true" ]] && tools+=('"maven"')
[[ "${gradle}" == "true" ]] && tools+=('"gradle"')

gatling_any="false"
if [[ "${#tools[@]}" -gt 0 ]]; then
  gatling_any="true"
  gatling_tools="[$(
    IFS=,
    echo "${tools[*]}"
  )]"
else
  gatling_tools="[]"
fi

if [[ "${jdk}" == "false" && "${gatling_any}" == "true" ]]; then
  target_ref="${CURRENT_TAG:-${HEAD_SHA}}"
  base_tag="$(find_base_jdk_tag "${target_ref}")"
  if [[ -n "${base_tag}" ]]; then
    if [[ "${MODE}" == "pr" || "${MODE}" == "main" ]] && valid_commit "${HEAD_SHA}" && jdk_changed_since "${base_tag}" "${HEAD_SHA}"; then
      jdk="true"
      base_jdk_version=""
    else
      base_jdk_version="${base_tag#v}"
    fi
  else
    echo "::warning::no prior v* tag found for base-jdk; enabling jdk build" >&2
    jdk="true"
  fi
fi

emit() {
  local line="$1"
  printf '%s\n' "${line}"
  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    printf '%s\n' "${line}" >>"${GITHUB_OUTPUT}"
  fi
}

emit "jdk=${jdk}"
emit "gatling_tools=${gatling_tools}"
emit "gatling_any=${gatling_any}"
emit "agent_runner=${agent_runner}"
emit "agent_builder=${agent_builder}"
emit "last_tag=${last_tag}"
emit "release_tag=${release_tag}"
emit "release_version=${release_version}"
emit "base_jdk_version=${base_jdk_version}"
