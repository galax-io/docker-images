#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

# Verifies reproducible, pinned, and synchronized inputs across Dockerfiles, scripts, and workflows:
#   1. No `:latest` or `=latest` defaults in *.Dockerfile
#   2. Every external FROM in *.Dockerfile (and global ARG BASE=/JDK=) is pinned by @sha256:<64 hex>
#   3. Every non-local `uses:` in workflows and composite actions is pinned to a 40-char commit SHA
#   4. resources/sbt-warmup.sh default_templates_ref() does not fall back to `main` (uses a v* tag)
#   5. .github/versions.env matches Dockerfile ARG defaults
#   6. .github/workflows/_build-images.yml explicitly passes GALAXIO_CLI_VERSION, GALAXIO_CLI_CHECKSUM, and BUILDER_TOOL
#   7. tests/fixtures/* toolchain and Gatling versions match .github/versions.env
#   8. COPY/ADD --link instructions with --chown use numeric --chown=65532:65532 only
#
# Usage: check-inputs.sh [REPO_ROOT]

REPO_ROOT="${1:-$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"

errors=0
err() {
  printf 'FAIL: %s\n' "$1" >&2
  errors=$((errors + 1))
}

get_env_val() {
  local key="$1"
  awk -F= -v k="${key}" '$1 == k { print substr($0, length(k) + 2); exit }' "${REPO_ROOT}/.github/versions.env"
}

get_df_arg() {
  local file="$1"
  local key="$2"
  awk -v k="${key}" '
    $1 == "ARG" {
      line = $2
      idx = index(line, "=")
      if (idx > 0 && substr(line, 1, idx - 1) == k) {
        print substr(line, idx + 1)
        exit
      }
    }
  ' "${file}"
}

check_dockerfiles() {
  local df base_name stages ref alias_name line arg_val chown_val upper_line
  local sha_re='@sha256:[0-9a-f]{64}$'
  local df_files=("${REPO_ROOT}"/*.Dockerfile)

  for df in "${df_files[@]}"; do
    [[ -f "${df}" ]] || continue
    base_name="$(basename "${df}")"

    if grep -nE '([:=])latest([[:space:]]|$)' "${df}" >/dev/null 2>&1; then
      err "${base_name}: contains forbidden 'latest' tag or default"
    fi

    stages=" "
    while IFS= read -r line; do
      upper_line="$(tr '[:lower:]' '[:upper:]' <<<"${line}")"
      if [[ "${upper_line}" =~ ^[[:space:]]*(COPY|ADD)[[:space:]].*--LINK ]] &&
        [[ "${line}" =~ --[Cc][Hh][Oo][Ww][Nn]=([^[:space:]]+) ]]; then
        chown_val="${BASH_REMATCH[1]}"
        if [[ "${chown_val}" != "65532:65532" ]]; then
          err "${base_name}: COPY/ADD --link uses --chown=${chown_val} (expected 65532:65532)"
        fi
      fi
      case "${line}" in
        ARG\ BASE=* | ARG\ JDK=*)
          arg_val="${line#*=}"
          if ! [[ "${arg_val}" =~ ${sha_re} ]]; then
            err "${base_name}: ${line} is not pinned by @sha256 digest"
          fi
          ;;
        FROM\ *)
          read -r _ ref _ <<<"${line}"
          if [[ "${ref}" == --* ]]; then
            read -r _ _ ref _ <<<"${line}"
          fi
          alias_name="$(awk '{ for (i=1; i<=NF; i++) if (toupper($i)=="AS") { print $(i+1); exit } }' <<<"${line}")"
          if [[ "${stages}" == *" ${ref} "* ]]; then
            :
          elif [[ "${ref}" =~ ^(jdk|warmup|warmup-maven|warmup-gradle)-\$\{JAVA_VERSION\}$ ]]; then
            :
          elif [[ "${ref}" =~ ^tool-\$\{BUILDER_TOOL\}$ ]]; then
            :
          elif [[ "${ref}" =~ ^\$\{(BASE_REF|BUILDER_REF|RUNTIME_REF|RUNNER_IMAGE|BASE|JDK)\}$ ]]; then
            :
          elif ! [[ "${ref}" =~ ${sha_re} ]]; then
            err "${base_name}: FROM ${ref} is not pinned by @sha256 digest"
          fi
          if [[ -n "${alias_name}" ]]; then
            stages="${stages}${alias_name} "
          fi
          ;;
      esac
    done <"${df}"
  done
}

check_action_pins() {
  local f line ref
  local sha_re='@[0-9a-f]{40}([[:space:]]|$)'
  for f in "${REPO_ROOT}"/.github/workflows/*.yml "${REPO_ROOT}"/.github/actions/*/action.yml; do
    [[ -f "${f}" ]] || continue
    while IFS= read -r line; do
      ref="$(sed -E 's/^[[:space:]]*(-[[:space:]]*)?uses:[[:space:]]*//; s/[[:space:]]+#.*$//' <<<"${line}")"
      [[ "${ref}" == ./* ]] && continue
      if ! [[ "${ref}" =~ ${sha_re} ]]; then
        err "${f#"${REPO_ROOT}/"}: uses '${ref}' is not pinned to a 40-char commit SHA"
      fi
    done < <(grep -E '^[[:space:]]*(-[[:space:]]*)?uses:[[:space:]]*' "${f}" || true)
  done
}

check_warmup_ref() {
  local warmup="${REPO_ROOT}/resources/sbt-warmup.sh"
  [[ -f "${warmup}" ]] || {
    err "missing resources/sbt-warmup.sh"
    return
  }
  local fn_body
  fn_body="$(awk '/^default_templates_ref\(\)/ { in_fn = 1 } in_fn { print } in_fn && /^\}/ { exit }' "${warmup}")"
  if grep -qF '"main"' <<<"${fn_body}"; then
    err "resources/sbt-warmup.sh: default_templates_ref() must not fall back to 'main'"
  fi
  if ! grep -qE '"v[0-9]+\.[0-9]+\.[0-9]+"' <<<"${fn_body}"; then
    err "resources/sbt-warmup.sh: default_templates_ref() must default to a vX.Y.Z tag"
  fi
}

check_version_sync() {
  local env_file="${REPO_ROOT}/.github/versions.env"
  [[ -f "${env_file}" ]] || {
    err "missing .github/versions.env"
    return
  }

  local pair file key expected actual
  for pair in \
    "java.Dockerfile:GALAXIO_CLI_VERSION" \
    "java.Dockerfile:GALAXIO_CLI_CHECKSUM" \
    "java.Dockerfile:GALAXIO_CLI_CHECKSUM_ARM64" \
    "gatling-builder.Dockerfile:SBT_VERSION" \
    "gatling-builder.Dockerfile:SCALA_VERSION" \
    "gatling-builder.Dockerfile:SCALA_CHECKSUM" \
    "gatling-builder.Dockerfile:PICATINNY_VERSION" \
    "gatling-builder.Dockerfile:GATLING_VERSION" \
    "gatling-builder.Dockerfile:GATLING_SBT_VERSION" \
    "gatling-builder.Dockerfile:GALAXIO_CLI_VERSION" \
    "gatling-builder.Dockerfile:GALAXIO_CLI_CHECKSUM" \
    "gatling-builder.Dockerfile:GALAXIO_CLI_CHECKSUM_ARM64" \
    "gatling-builder.Dockerfile:MAVEN_VERSION" \
    "gatling-builder.Dockerfile:GRADLE_VERSION"; do
    file="${pair%%:*}"
    key="${pair#*:}"
    [[ -f "${REPO_ROOT}/${file}" ]] || continue
    expected="$(get_env_val "${key}")"
    actual="$(get_df_arg "${REPO_ROOT}/${file}" "${key}")"
    if [[ -z "${expected}" ]]; then
      err ".github/versions.env: missing ${key}"
    elif [[ "${actual}" != "${expected}" ]]; then
      err "${file}: ARG ${key}=${actual} does not match .github/versions.env (${expected})"
    fi
  done
}

check_explicit_build_args() {
  local wf="${REPO_ROOT}/.github/workflows/_build-images.yml"
  [[ -f "${wf}" ]] || {
    err "missing .github/workflows/_build-images.yml"
    return
  }
  local count_ver count_sum count_tool
  count_ver="$(grep -c 'GALAXIO_CLI_VERSION=' "${wf}" || true)"
  count_sum="$(grep -c 'GALAXIO_CLI_CHECKSUM=' "${wf}" || true)"
  count_tool="$(grep -c 'echo "BUILDER_TOOL=\${TOOL}"' "${wf}" || true)"
  if [[ "${count_ver}" -lt 3 ]]; then
    err ".github/workflows/_build-images.yml: expected GALAXIO_CLI_VERSION passed explicitly in build-jdk, local base-jdk, and sbt tool args (found ${count_ver})"
  fi
  if [[ "${count_sum}" -lt 3 ]]; then
    err ".github/workflows/_build-images.yml: expected GALAXIO_CLI_CHECKSUM passed explicitly in build-jdk, local base-jdk, and sbt tool args (found ${count_sum})"
  fi
  if [[ "${count_tool}" -lt 2 ]]; then
    err ".github/workflows/_build-images.yml: expected BUILDER_TOOL=\${TOOL} passed explicitly in both build-gatling-chain and publish-gatling-chain (found ${count_tool})"
  fi
}

check_fixture_version_sync() {
  local env_file="${REPO_ROOT}/.github/versions.env"
  [[ -f "${env_file}" ]] || {
    err "missing .github/versions.env"
    return
  }

  local sbt_ver scala_ver gatling_ver gatling_sbt_ver
  sbt_ver="$(get_env_val "SBT_VERSION")"
  scala_ver="$(get_env_val "SCALA_VERSION")"
  gatling_ver="$(get_env_val "GATLING_VERSION")"
  gatling_sbt_ver="$(get_env_val "GATLING_SBT_VERSION")"

  local check file needle label
  for check in \
    "tests/fixtures/sbt/project/build.properties|sbt.version=${sbt_ver}|SBT_VERSION=${sbt_ver}" \
    "tests/fixtures/sbt/build.sbt|scalaVersion := \"${scala_ver}\"|SCALA_VERSION=${scala_ver}" \
    "tests/fixtures/sbt/build.sbt|\"gatling-charts-highcharts\" % \"${gatling_ver}\"|GATLING_VERSION=${gatling_ver}" \
    "tests/fixtures/sbt/build.sbt|\"gatling-test-framework\" % \"${gatling_ver}\"|GATLING_VERSION=${gatling_ver}" \
    "tests/fixtures/sbt/project/plugins.sbt|\"gatling-sbt\" % \"${gatling_sbt_ver}\"|GATLING_SBT_VERSION=${gatling_sbt_ver}" \
    "tests/fixtures/maven/pom.xml|<gatling.version>${gatling_ver}</gatling.version>|GATLING_VERSION=${gatling_ver}" \
    "tests/fixtures/gradle/build.gradle|gatling-charts-highcharts:${gatling_ver}|GATLING_VERSION=${gatling_ver}"; do
    IFS='|' read -r file needle label <<<"${check}"
    if [[ ! -f "${REPO_ROOT}/${file}" ]]; then
      err "missing ${file}"
    elif ! grep -qF -- "${needle}" "${REPO_ROOT}/${file}"; then
      err "${file}: expected '${needle}' matching .github/versions.env (${label})"
    fi
  done
}

check_dockerfiles
check_action_pins
check_warmup_ref
check_version_sync
check_explicit_build_args
check_fixture_version_sync

if [[ "${errors}" -gt 0 ]]; then
  printf 'check-inputs: %d error(s) found\n' "${errors}" >&2
  exit 1
fi

echo "ok: all inputs are pinned, explicit, and synchronized"
