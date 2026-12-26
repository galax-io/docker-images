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
#   jdk, gatling_tools (JSON array), gatling_any,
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

jdk="false"
sbt="false"
maven="false"
gradle="false"
last_tag=""
release_tag=""
release_version=""
base_jdk_version=""

enable_all() {
  jdk="true"
  sbt="true"
  maven="true"
  gradle="true"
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
apply_versions_env_diff() {
  local base="$1"
  local head="$2"
  local line key diff_out="" rc=0

  diff_out="$(git diff -U0 --no-renames "${base}" "${head}" -- .github/versions.env)" || rc=$?
  if [[ "${rc}" -ne 0 ]]; then
    echo "::warning::git diff exited ${rc} for .github/versions.env (${base}..${head}); failing open" >&2
    enable_all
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
            enable_all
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
            enable_all
            ;;
        esac
        ;;
      + | -) continue ;;
      *)
        enable_all
        ;;
    esac
  done <<<"${diff_out}"
}

# Maps each 1-based line of a gatling-builder.Dockerfile revision to sbt|maven|gradle|all.
classify_builder_lines() {
  local rev="$1"
  git show "${rev}:gatling-builder.Dockerfile" 2>/dev/null | awk '
    BEGIN { stage = "global" }
    {
      if ($1 == "FROM") {
        alias = ""
        for (i = 2; i <= NF; i++) {
          if (toupper($i) == "AS" && i + 1 <= NF) {
            alias = $(i + 1)
            break
          }
        }
        if (alias ~ /^warmup-maven/ || alias == "tool-maven") {
          stage = "maven"
        } else if (alias ~ /^warmup-gradle/ || alias == "tool-gradle") {
          stage = "gradle"
        } else if (alias == "warmup-sbt" || alias == "tool-sbt") {
          stage = "sbt"
        } else {
          stage = "all"
        }
        print stage
        next
      }
      if (stage == "global") {
        if ($0 ~ /^#[[:space:]]*(syntax|escape|check)[[:space:]]*=/) {
          print "all"
        } else if ($0 ~ /^ARG[[:space:]]+MAVEN_/) {
          print "maven"
        } else if ($0 ~ /^ARG[[:space:]]+GRADLE_/) {
          print "gradle"
        } else if ($0 ~ /^ARG[[:space:]]+(SBT_|SCALA_|GATLING_SBT_|PICATINNY_|GALAXIO_CLI_)/) {
          print "sbt"
        } else if ($0 ~ /^[[:space:]]*(#|$)/) {
          print "comment"
        } else {
          print "all"
        }
      } else {
        print stage
      }
    }
  '
}

# Sets Gatling tool scope flags based on changed stages/ARGs in gatling-builder.Dockerfile.
apply_builder_dockerfile_diff() {
  local base="$1"
  local head="$2"
  local diff_out="" rc=0
  local base_map="" head_map=""
  local line old_start old_count new_start new_count i scope

  if ! base_map="$(classify_builder_lines "${base}")" || [[ -z "${base_map}" ]] ||
    ! head_map="$(classify_builder_lines "${head}")" || [[ -z "${head_map}" ]]; then
    enable_gatling_all
    return 0
  fi

  diff_out="$(git diff -U0 --no-renames "${base}" "${head}" -- gatling-builder.Dockerfile)" || rc=$?
  if [[ "${rc}" -ne 0 ]]; then
    echo "::warning::git diff exited ${rc} for gatling-builder.Dockerfile (${base}..${head}); failing open" >&2
    enable_gatling_all
    return 0
  fi

  local -a base_scopes=() head_scopes=()
  while IFS= read -r line; do
    base_scopes+=("${line}")
  done <<<"${base_map}"
  while IFS= read -r line; do
    head_scopes+=("${line}")
  done <<<"${head_map}"

  while IFS= read -r line; do
    [[ "${line}" == @@* ]] || continue
    if [[ "${line}" =~ ^@@\ -([0-9]+)(,([0-9]+))?\ \+([0-9]+)(,([0-9]+))?\ @@ ]]; then
      old_start="${BASH_REMATCH[1]}"
      old_count="${BASH_REMATCH[3]:-1}"
      new_start="${BASH_REMATCH[4]}"
      new_count="${BASH_REMATCH[6]:-1}"

      for ((i = 0; i < old_count; i++)); do
        scope="${base_scopes[old_start + i - 1]:-all}"
        case "${scope}" in
          comment) continue ;;
          sbt) sbt="true" ;;
          maven) maven="true" ;;
          gradle) gradle="true" ;;
          *)
            enable_gatling_all
            return 0
            ;;
        esac
      done
      for ((i = 0; i < new_count; i++)); do
        scope="${head_scopes[new_start + i - 1]:-all}"
        case "${scope}" in
          comment) continue ;;
          sbt) sbt="true" ;;
          maven) maven="true" ;;
          gradle) gradle="true" ;;
          *)
            enable_gatling_all
            return 0
            ;;
        esac
      done
    else
      enable_gatling_all
      return 0
    fi
  done <<<"${diff_out}"
}

# Evaluates whether diff $1..$2 touches each scope.
eval_diff() {
  local base="$1"
  local head="$2"
  local rc=0
  local files=""
  local path

  files="$(git diff --name-only --no-renames "${base}" "${head}")" || rc=$?
  if [[ "${rc}" -ne 0 ]]; then
    echo "::warning::git diff exited ${rc} for ${base}..${head}; failing open" >&2
    enable_all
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
        enable_all
        ;;
      .github/versions.env)
        apply_versions_env_diff "${base}" "${head}"
        ;;
      java.Dockerfile)
        jdk="true"
        enable_gatling_all
        ;;
      gatling-builder.Dockerfile)
        apply_builder_dockerfile_diff "${base}" "${head}"
        ;;
      resources/sbt-warmup.sh | resources/sbt-rt-stub.sh | resources/sbt-wrapper.sh | tests/fixtures/sbt/*)
        sbt="true"
        ;;
      resources/maven-warmup.sh | tests/fixtures/maven/*)
        maven="true"
        ;;
      resources/gradle-warmup.sh | tests/fixtures/gradle/*)
        gradle="true"
        ;;
      gatling-runtime.Dockerfile | gatling-debug.Dockerfile | tests/test_runtime_smoke.sh | tests/run_gatling_simulation.sh)
        enable_gatling_all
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
    eval_diff "${prev}" "${t}"
    if [[ "${jdk}" == "true" ]]; then
      result="${t}"
      break
    fi
  done

  jdk="${saved_jdk}"
  sbt="${saved_sbt}"
  maven="${saved_maven}"
  gradle="${saved_gradle}"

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
  local changed=1

  jdk="false"
  sbt="false"
  maven="false"
  gradle="false"
  eval_diff "${base}" "${head}"
  if [[ "${jdk}" == "true" ]]; then
    changed=0
  fi

  jdk="${saved_jdk}"
  sbt="${saved_sbt}"
  maven="${saved_maven}"
  gradle="${saved_gradle}"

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
    enable_all
  else
    eval_diff "${last_tag}" "${CURRENT_TAG}"
  fi
elif [[ "${MODE}" == "dispatch" ]] || [[ "${MODE}" == "pr" && "${BASE_REF}" == release/* ]]; then
  enable_all
else
  if ! valid_commit "${BASE_SHA}" || ! valid_commit "${HEAD_SHA}"; then
    enable_all
  else
    eval_diff "${BASE_SHA}" "${HEAD_SHA}"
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
emit "last_tag=${last_tag}"
emit "release_tag=${release_tag}"
emit "release_version=${release_version}"
emit "base_jdk_version=${base_jdk_version}"
