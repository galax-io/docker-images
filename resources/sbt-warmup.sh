#!/usr/bin/env sh
# SPDX-License-Identifier: Apache-2.0

set -eu

sbtVersion="${1}"
gatlingVersion="${2}"
picatinnyVersion="${3}"
gatlingSbt="${4}"

start_dir="$(pwd)"
SBT_HOME="${SBT_HOME:-/home/sbtuser/.sbt}"
COURSIER_CACHE="${COURSIER_CACHE:-${SBT_HOME}/.cache/coursier/v1}"
GALAXIO_TEMPLATE_REGISTRY="${GALAXIO_TEMPLATE_REGISTRY:-}"
GALAXIO_TEMPLATE_NAME="${GALAXIO_TEMPLATE_NAME:-gatling/scala-sbt}"
GALAXIO_WARMUP_DIR="${GALAXIO_WARMUP_DIR:-warmup}"
GALAXIO_MINIMAL_WARMUP_DIR="${GALAXIO_MINIMAL_WARMUP_DIR:-warmup-minimal}"
GALAXIO_WARMUP_VALUES_FILE="${GALAXIO_WARMUP_VALUES_FILE:-warmup-values.yaml}"
GALAXIO_TEMPLATE_REGISTRY_DIR="${GALAXIO_TEMPLATE_REGISTRY_DIR:-galaxio-template-registry}"
GALAXIO_TEMPLATES_DIR="${GALAXIO_TEMPLATES_DIR:-templates-gatling-source}"
GALAXIO_TEMPLATES_REPOSITORY="${GALAXIO_TEMPLATES_REPOSITORY:-galax-io/templates-gatling}"
GALAXIO_TEMPLATES_REF="${GALAXIO_TEMPLATES_REF:-}"
GALAXIO_TEMPLATES_ARCHIVE_URL="${GALAXIO_TEMPLATES_ARCHIVE_URL:-}"
GALAXIO_TEMPLATES_CURL_RETRY_COUNT="${GALAXIO_TEMPLATES_CURL_RETRY_COUNT:-5}"
GALAXIO_TEMPLATES_CURL_RETRY_DELAY_SECONDS="${GALAXIO_TEMPLATES_CURL_RETRY_DELAY_SECONDS:-2}"
GALAXIO_TEMPLATES_CURL_CONNECT_TIMEOUT_SECONDS="${GALAXIO_TEMPLATES_CURL_CONNECT_TIMEOUT_SECONDS:-15}"
GALAXIO_TEMPLATES_CURL_MAX_TIME_SECONDS="${GALAXIO_TEMPLATES_CURL_MAX_TIME_SECONDS:-300}"
template_archive_tmp=""
effective_registry=""
cleaned_up=0
active_child_pid=""

cleanup_targets=""

validate_managed_path() {
  path="$1"

  case "${path}" in
    "" | / | . | .. | -*)
      printf 'Refusing unsafe managed path: %s\n' "${path}" >&2
      exit 1
      ;;
  esac
}

add_cleanup_target() {
  path="$1"

  validate_managed_path "${path}"

  cleanup_targets="${cleanup_targets}${cleanup_targets:+
}${path}"
}

remember_cleanup_target() {
  path="$1"

  if [ ! -e "${path}" ] && [ ! -L "${path}" ]; then
    add_cleanup_target "${path}"
  else
    validate_managed_path "${path}"
  fi
}

remove_lock_files() {
  if [ -d "${SBT_HOME}" ]; then
    find "${SBT_HOME}/" -name "*.lock" -type f -delete 2>/dev/null || true
  fi
  if [ -d "${COURSIER_CACHE}" ]; then
    find "${COURSIER_CACHE}/" -name "*.lock" -type f -delete 2>/dev/null || true
  fi
}

cleanup() {
  trap '' INT TERM
  [ "${cleaned_up}" -eq 0 ] || return 0
  cleaned_up=1

  cd "${start_dir}" 2>/dev/null || true

  if [ -n "${template_archive_tmp}" ]; then
    rm -f "${template_archive_tmp}" 2>/dev/null || true
  fi

  if [ -n "${cleanup_targets}" ]; then
    old_ifs="${IFS}"
    IFS='
'
    for path in ${cleanup_targets}; do
      rm -rf -- "${path}" 2>/dev/null || true
    done
    IFS="${old_ifs}"
  fi

  remove_lock_files
}

on_signal() {
  code="$1"
  trap - EXIT
  trap '' INT TERM
  if [ -n "${active_child_pid}" ]; then
    kill -TERM "${active_child_pid}" 2>/dev/null || true
    wait "${active_child_pid}" 2>/dev/null || true
    active_child_pid=""
  fi
  cleanup
  exit "${code}"
}

run_tracked() {
  "$@" &
  active_child_pid=$!
  child_rc=0
  wait "${active_child_pid}" || child_rc=$?
  active_child_pid=""
  return "${child_rc}"
}

remember_cleanup_target "${GALAXIO_WARMUP_DIR}"
remember_cleanup_target "${GALAXIO_MINIMAL_WARMUP_DIR}"
remember_cleanup_target "${GALAXIO_WARMUP_VALUES_FILE}"
remember_cleanup_target "${GALAXIO_TEMPLATE_REGISTRY_DIR}"
remember_cleanup_target "${GALAXIO_TEMPLATES_DIR}"

trap cleanup EXIT
trap 'on_signal 130' INT
trap 'on_signal 143' TERM

default_templates_ref() {
  case "${1}" in
    3.12.*)
      printf '%s\n' "v0.13.0"
      ;;
    *)
      printf '%s\n' "v0.17.1"
      ;;
  esac
}

prepare_local_registry() {
  templates_ref="${GALAXIO_TEMPLATES_REF}"
  if [ -z "${templates_ref}" ]; then
    templates_ref="$(default_templates_ref "${gatlingVersion}")"
  fi

  if [ -n "${GALAXIO_TEMPLATES_ARCHIVE_URL}" ]; then
    archive_url="${GALAXIO_TEMPLATES_ARCHIVE_URL}"
  else
    archive_scope="heads"
    case "${templates_ref}" in
      v*)
        archive_scope="tags"
        ;;
    esac
    archive_url="https://github.com/${GALAXIO_TEMPLATES_REPOSITORY}/archive/refs/${archive_scope}/${templates_ref}.tar.gz"
  fi

  mkdir -p "${GALAXIO_TEMPLATES_DIR}" "${GALAXIO_TEMPLATE_REGISTRY_DIR}"
  template_archive_tmp="$(mktemp)"
  run_tracked curl -fsSL \
    --retry "${GALAXIO_TEMPLATES_CURL_RETRY_COUNT}" \
    --retry-all-errors \
    --retry-delay "${GALAXIO_TEMPLATES_CURL_RETRY_DELAY_SECONDS}" \
    --connect-timeout "${GALAXIO_TEMPLATES_CURL_CONNECT_TIMEOUT_SECONDS}" \
    --max-time "${GALAXIO_TEMPLATES_CURL_MAX_TIME_SECONDS}" \
    -o "${template_archive_tmp}" \
    "${archive_url}"
  run_tracked tar -xz -C "${GALAXIO_TEMPLATES_DIR}" --strip-components=1 -f "${template_archive_tmp}"
  rm -f "${template_archive_tmp}"
  template_archive_tmp=""

  cat >"${GALAXIO_TEMPLATE_REGISTRY_DIR}/galaxio-registry.yaml" <<EOF
apiVersion: galaxio.io/v1
kind: TemplateRegistry
packs:
  - name: gatling
    source: local:./${GALAXIO_TEMPLATES_DIR}
EOF

  effective_registry="local:./${GALAXIO_TEMPLATE_REGISTRY_DIR}"
}

export SBT_HOME
export COURSIER_CACHE

effective_values_file="${GALAXIO_WARMUP_VALUES_FILE}"
if [ -e "${GALAXIO_WARMUP_VALUES_FILE}" ] || [ -L "${GALAXIO_WARMUP_VALUES_FILE}" ]; then
  effective_values_file="$(mktemp "${GALAXIO_WARMUP_VALUES_FILE}.tmp.XXXXXX")"
  add_cleanup_target "${effective_values_file}"
fi

mkdir -p "${COURSIER_CACHE}" "${SBT_HOME}/boot"
cat >"${effective_values_file}" <<EOF
Name: warmup
NameWord: warmup
Package: org.galaxio.performance
PackagePath: org/galaxio/performance
ScalaVersion: 2.13.18
SbtVersion: ${sbtVersion}
GatlingVersion: ${gatlingVersion}
SbtGatlingVersion: ${gatlingSbt}
GatlingPicatinnyVersion: ${picatinnyVersion}
BaseUrl: https://computer-database.gatling.io
BaseAuthUrl: https://computer-database.gatling.io/auth
WsBaseUrl: wss://computer-database.gatling.io/ws
ScenarioName: Warmup flow
KafkaPluginEnabled: "true"
JdbcPluginEnabled: "true"
AmqpPluginEnabled: "true"
StartupBannerEnabled: "false"
DiagnosticsEnabled: "false"
EOF

effective_registry="${GALAXIO_TEMPLATE_REGISTRY}"
if [ -z "${effective_registry}" ]; then
  prepare_local_registry
fi

run_tracked galaxio template configure --registry "${effective_registry}"
run_tracked galaxio template init "${GALAXIO_TEMPLATE_NAME}" \
  --destination "./${GALAXIO_WARMUP_DIR}" \
  --values "./${effective_values_file}"

cd "./${GALAXIO_WARMUP_DIR}"
run_tracked sbt update compile "Gatling / compile"
cd "${start_dir}"

mkdir -p "./${GALAXIO_MINIMAL_WARMUP_DIR}/project"
cat >"./${GALAXIO_MINIMAL_WARMUP_DIR}/project/build.properties" <<EOF
sbt.version=${sbtVersion}
EOF
cat >"./${GALAXIO_MINIMAL_WARMUP_DIR}/project/plugins.sbt" <<EOF
addSbtPlugin("io.gatling" % "gatling-sbt" % "${gatlingSbt}")
EOF
cat >"./${GALAXIO_MINIMAL_WARMUP_DIR}/build.sbt" <<EOF
enablePlugins(GatlingPlugin)

scalaVersion := "${SCALA_VERSION:-2.13.18}"

libraryDependencies += "io.gatling.highcharts" % "gatling-charts-highcharts" % "${gatlingVersion}" % "test"
libraryDependencies += "io.gatling" % "gatling-test-framework" % "${gatlingVersion}" % "test"
EOF

cd "./${GALAXIO_MINIMAL_WARMUP_DIR}"
run_tracked sbt update "Gatling / compile"
cd "${start_dir}"
