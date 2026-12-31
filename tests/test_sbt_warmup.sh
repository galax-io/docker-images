#!/usr/bin/env sh

set -eu

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
SCRIPT="${REPO_ROOT}/resources/sbt-warmup.sh"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

assert_file_contains() {
  file="$1"
  pattern="$2"
  grep -F -- "$pattern" "$file" >/dev/null 2>&1 || fail "expected '$pattern' in $file"
}

assert_file_equals() {
  path="$1"
  expected="$2"
  actual="$(cat "$path")"
  [ "${actual}" = "${expected}" ] || fail "expected '$path' to equal '$expected', got '$actual'"
}

assert_not_exists() {
  path="$1"
  [ ! -e "$path" ] || fail "expected $path to be removed"
}

assert_exists() {
  path="$1"
  [ -e "$path" ] || fail "expected $path to exist"
}

assert_no_lock_files() {
  for dir in "$@"; do
    [ -d "${dir}" ] || fail "expected directory ${dir} to exist when checking lock files"
    locks="$(find "${dir}" -name '*.lock' -type f)"
    [ -z "${locks}" ] || fail "expected no *.lock files in ${dir}, found: ${locks}"
  done
}

assert_dir_empty() {
  dir="$1"
  [ -d "${dir}" ] || fail "expected directory ${dir} to exist"
  leftovers="$(find "${dir}" -mindepth 1 -maxdepth 1)"
  [ -z "${leftovers}" ] || fail "expected ${dir} to be empty, found: ${leftovers}"
}

wait_for_marker() {
  marker="$1"
  expected="$2"
  owner_pid="$3"
  waited=0
  while [ "${waited}" -lt 100 ]; do
    if [ -f "${marker}" ] && [ "$(cat "${marker}")" = "${expected}" ]; then
      return 0
    fi
    sleep 0.05
    waited=$((waited + 1))
  done
  kill -KILL "${owner_pid}" 2>/dev/null || true
  wait "${owner_pid}" 2>/dev/null || true
  fail "timed out waiting for marker ${marker} to equal '${expected}'"
}

install_common_mocks() {
  mockbin="$1"

  cat >"${mockbin}/galaxio" <<'EOF'
#!/usr/bin/env sh
set -eu
printf 'galaxio|pwd=%s|%s\n' "$(pwd)" "$*" >> "${TEST_LOG_FILE}"
if [ "${1:-}" = "template" ] && [ "${2:-}" = "init" ]; then
  dest=""
  values=""
  prev=""
  for arg in "$@"; do
    if [ "${prev}" = "--destination" ]; then
      dest="${arg}"
    fi
    if [ "${prev}" = "--values" ]; then
      values="${arg}"
    fi
    prev="${arg}"
  done
  [ -n "${dest}" ] || exit 91
  mkdir -p "${dest}"
  [ -z "${values}" ] || cp "${values}" "${TEST_VALUES_SNAPSHOT}"
fi
EOF
  chmod +x "${mockbin}/galaxio"

  cat >"${mockbin}/sbt" <<'EOF'
#!/usr/bin/env sh
set -eu
printf 'sbt|pwd=%s|%s\n' "$(pwd)" "$*" >> "${TEST_LOG_FILE}"
call_num=1
if [ -n "${TEST_SBT_CALLS_FILE:-}" ]; then
  if [ -f "${TEST_SBT_CALLS_FILE}" ]; then
    prev_calls="$(cat "${TEST_SBT_CALLS_FILE}")"
    call_num=$((prev_calls + 1))
  fi
  printf '%s' "${call_num}" > "${TEST_SBT_CALLS_FILE}"
fi
if [ "${MOCK_SBT_CREATE_LOCKS:-false}" = "true" ]; then
  mkdir -p "${SBT_HOME}/boot" "${SBT_HOME}/1.0" "${COURSIER_CACHE}/v1"
  : >"${SBT_HOME}/boot/sbt.boot.lock"
  : >"${SBT_HOME}/1.0/nested.lock"
  : >"${COURSIER_CACHE}/v1/cache.lock"
fi
if [ "${MOCK_SBT_SLEEP_ON_CALL:-0}" -eq "${call_num}" ]; then
  if [ -n "${TEST_SBT_PID_FILE:-}" ]; then
    printf '%s' "$$" > "${TEST_SBT_PID_FILE}"
  fi
  if [ -n "${TEST_SBT_STARTED_FILE:-}" ]; then
    printf '%s' "${call_num}" > "${TEST_SBT_STARTED_FILE}"
  fi
  exec sleep "${MOCK_SBT_SLEEP_SECONDS:-30}"
fi
if [ "${MOCK_SBT_FAIL_ON_CALL:-0}" -eq "${call_num}" ]; then
  exit "${MOCK_SBT_EXIT_CODE:-1}"
fi
EOF
  chmod +x "${mockbin}/sbt"
}

prepare_archive_and_curl() {
  tmpdir="$1"
  mockbin="$2"
  archive_root="${tmpdir}/archive-root"
  archive_payload="${tmpdir}/templates.tar.gz"

  mkdir -p "${archive_root}/galaxio-pack/scala-sbt/files"
  cat >"${archive_root}/galaxio-pack/galaxio-pack.yaml" <<'EOF'
apiVersion: galaxio.io/v1
kind: TemplatePack
name: gatling
version: 0.0.0
templates:
  - name: scala-sbt
    version: 0.0.0
    path: scala-sbt
EOF
  cat >"${archive_root}/galaxio-pack/scala-sbt/galaxio-template.yaml" <<'EOF'
apiVersion: galaxio.io/v1
kind: Template
name: scala-sbt
engine: go-template
inputs: {}
files:
  - from: files
    to: .
EOF
  printf 'warmup\n' >"${archive_root}/galaxio-pack/scala-sbt/files/README.md"
  tar -C "${archive_root}" -czf "${archive_payload}" galaxio-pack

  cat >"${mockbin}/curl" <<'EOF'
#!/usr/bin/env sh
set -eu
printf 'curl|pwd=%s|%s\n' "$(pwd)" "$*" >> "${TEST_LOG_FILE}"
if [ -n "${TEST_CURL_PID_FILE:-}" ]; then
  printf '%s' "$$" > "${TEST_CURL_PID_FILE}"
fi
if [ -n "${TEST_CURL_STARTED_FILE:-}" ]; then
  printf 'started' > "${TEST_CURL_STARTED_FILE}"
fi
if [ -n "${MOCK_CURL_SLEEP_SECONDS:-}" ]; then
  exec sleep "${MOCK_CURL_SLEEP_SECONDS}"
fi
if [ -n "${MOCK_CURL_FAIL_EXIT_CODE:-}" ]; then
  exit "${MOCK_CURL_FAIL_EXIT_CODE}"
fi
output_file=""
prev=""
for arg in "$@"; do
  if [ "${prev}" = "-o" ]; then
    output_file="${arg}"
  fi
  prev="${arg}"
done

if [ -n "${output_file}" ]; then
  cp "${TEST_ARCHIVE_FILE}" "${output_file}"
else
  cat "${TEST_ARCHIVE_FILE}"
fi
EOF
  chmod +x "${mockbin}/curl"
}

run_warmup_exec() {
  sbt_arg="$1"
  gatling_arg="$2"
  picatinny_arg="$3"
  gatling_sbt_arg="$4"
  shift 4

  cd "${workdir}"
  if [ "${TEST_RESET_SIGINT:-false}" = "true" ]; then
    exec env PATH="${mockbin}:${PATH}" \
      TEST_LOG_FILE="${log_file}" \
      TEST_VALUES_SNAPSHOT="${values_snapshot}" \
      TEST_ARCHIVE_FILE="${tmpdir}/templates.tar.gz" \
      SBT_HOME="${sbt_home}" \
      COURSIER_CACHE="${coursier_cache}" \
      "$@" \
      perl -e '$SIG{INT} = "DEFAULT"; exec @ARGV' -- \
      sh "${SCRIPT}" "${sbt_arg}" "${gatling_arg}" "${picatinny_arg}" "${gatling_sbt_arg}"
  fi
  exec env PATH="${mockbin}:${PATH}" \
    TEST_LOG_FILE="${log_file}" \
    TEST_VALUES_SNAPSHOT="${values_snapshot}" \
    TEST_ARCHIVE_FILE="${tmpdir}/templates.tar.gz" \
    SBT_HOME="${sbt_home}" \
    COURSIER_CACHE="${coursier_cache}" \
    "$@" \
    sh "${SCRIPT}" "${sbt_arg}" "${gatling_arg}" "${picatinny_arg}" "${gatling_sbt_arg}"
}

run_warmup() {
  (run_warmup_exec "$@")
}

run_case() {
  case_name="$1"
  registry="$2"
  template_name="$3"
  archive_url="$4"
  expected_registry="$5"

  tmpdir="$(mktemp -d)"
  trap 'rm -rf "$tmpdir"' EXIT INT TERM

  mockbin="${tmpdir}/mockbin"
  workdir="${tmpdir}/work"
  sbt_home="${tmpdir}/sbt-home"
  coursier_cache="${tmpdir}/coursier-cache"
  log_file="${tmpdir}/commands.log"
  values_snapshot="${tmpdir}/warmup-values.snapshot"

  mkdir -p "${mockbin}" "${workdir}" "${sbt_home}" "${coursier_cache}"
  install_common_mocks "${mockbin}"
  prepare_archive_and_curl "${tmpdir}" "${mockbin}"

  mkdir -p "${sbt_home}/boot"
  : >"${sbt_home}/boot/bootstrap.lock"

  run_warmup 1.11.3 3.13.5 1.10.4 4.18.1 \
    MOCK_SBT_CREATE_LOCKS="true" \
    GALAXIO_WARMUP_DIR="warmup-project" \
    GALAXIO_MINIMAL_WARMUP_DIR="warmup-minimal" \
    GALAXIO_WARMUP_VALUES_FILE="warmup-values.yaml" \
    GALAXIO_TEMPLATE_REGISTRY="${registry}" \
    GALAXIO_TEMPLATE_NAME="${template_name}" \
    GALAXIO_TEMPLATES_ARCHIVE_URL="${archive_url}" \
    GALAXIO_TEMPLATE_REGISTRY_DIR="warmup-registry" \
    GALAXIO_TEMPLATES_DIR="warmup-templates"

  assert_exists "${values_snapshot}"
  assert_file_contains "${values_snapshot}" "SbtVersion: 1.11.3"
  assert_file_contains "${values_snapshot}" "GatlingVersion: 3.13.5"
  assert_file_contains "${values_snapshot}" "GatlingPicatinnyVersion: 1.10.4"
  assert_file_contains "${values_snapshot}" "SbtGatlingVersion: 4.18.1"

  if [ -n "${archive_url}" ]; then
    assert_file_contains "${log_file}" "curl|"
    assert_file_contains "${log_file}" "--retry 5"
    assert_file_contains "${log_file}" "--retry-all-errors"
    assert_file_contains "${log_file}" "--retry-delay 2"
    assert_file_contains "${log_file}" "--connect-timeout 15"
    assert_file_contains "${log_file}" "--max-time 300"
    assert_file_contains "${log_file}" "-o "
    assert_file_contains "${log_file}" "${archive_url}"
  fi
  assert_file_contains "${log_file}" "galaxio|pwd=${workdir}|template configure --registry ${expected_registry}"
  assert_file_contains "${log_file}" "galaxio|pwd=${workdir}|template init ${template_name} --destination ./warmup-project --values ./warmup-values.yaml"
  assert_file_contains "${log_file}" "sbt|pwd=${workdir}/warmup-project|update compile Gatling / compile"
  assert_file_contains "${log_file}" "sbt|pwd=${workdir}/warmup-minimal|update Gatling / compile"

  assert_not_exists "${workdir}/warmup-project"
  assert_not_exists "${workdir}/warmup-minimal"
  assert_not_exists "${workdir}/warmup-values.yaml"
  assert_not_exists "${workdir}/warmup-registry"
  assert_not_exists "${workdir}/warmup-templates"
  assert_no_lock_files "${sbt_home}" "${coursier_cache}"

  rm -rf "${tmpdir}"
  trap - EXIT INT TERM
  printf 'PASS: %s\n' "${case_name}"
}

run_preserve_existing_paths_case() {
  tmpdir="$(mktemp -d)"
  trap 'rm -rf "$tmpdir"' EXIT INT TERM

  mockbin="${tmpdir}/mockbin"
  workdir="${tmpdir}/work"
  sbt_home="${tmpdir}/sbt-home"
  coursier_cache="${tmpdir}/coursier-cache"
  log_file="${tmpdir}/commands.log"
  values_snapshot="${tmpdir}/warmup-values.snapshot"

  mkdir -p "${mockbin}" "${workdir}" "${sbt_home}" "${coursier_cache}"
  install_common_mocks "${mockbin}"
  prepare_archive_and_curl "${tmpdir}" "${mockbin}"

  mkdir -p "${sbt_home}/boot"
  : >"${sbt_home}/boot/bootstrap.lock"

  mkdir -p "${workdir}/warmup-project"
  printf 'keep me\n' >"${workdir}/warmup-project/existing.txt"
  printf 'keep me\n' >"${workdir}/warmup-values.yaml"

  run_warmup 1.11.3 3.13.5 1.10.4 4.18.1 \
    MOCK_SBT_CREATE_LOCKS="true" \
    GALAXIO_WARMUP_DIR="warmup-project" \
    GALAXIO_MINIMAL_WARMUP_DIR="warmup-minimal" \
    GALAXIO_WARMUP_VALUES_FILE="warmup-values.yaml" \
    GALAXIO_TEMPLATE_NAME="custom/scala-sbt" \
    GALAXIO_TEMPLATES_ARCHIVE_URL="https://example.invalid/templates-gatling.tar.gz" \
    GALAXIO_TEMPLATE_REGISTRY_DIR="warmup-registry" \
    GALAXIO_TEMPLATES_DIR="warmup-templates"

  assert_exists "${values_snapshot}"
  assert_exists "${workdir}/warmup-project"
  assert_exists "${workdir}/warmup-project/existing.txt"
  assert_exists "${workdir}/warmup-values.yaml"
  assert_file_equals "${workdir}/warmup-values.yaml" "keep me"
  assert_not_exists "${workdir}/warmup-registry"
  assert_not_exists "${workdir}/warmup-templates"
  assert_file_contains "${log_file}" "galaxio|pwd=${workdir}|template init custom/scala-sbt --destination ./warmup-project --values ./warmup-values.yaml.tmp."
  assert_no_lock_files "${sbt_home}" "${coursier_cache}"

  rm -rf "${tmpdir}"
  trap - EXIT INT TERM
  printf 'PASS: existing paths are preserved and new paths are cleaned up\n'
}

run_sbt_failure_cleanup_case() {
  case_name="$1"
  fail_on_call="$2"
  expected_rc="$3"

  tmpdir="$(mktemp -d)"
  trap 'rm -rf "$tmpdir"' EXIT INT TERM

  mockbin="${tmpdir}/mockbin"
  workdir="${tmpdir}/work"
  sbt_home="${tmpdir}/sbt-home"
  coursier_cache="${tmpdir}/coursier-cache"
  log_file="${tmpdir}/commands.log"
  values_snapshot="${tmpdir}/warmup-values.snapshot"
  calls_file="${tmpdir}/sbt.calls"

  mkdir -p "${mockbin}" "${workdir}" "${sbt_home}" "${coursier_cache}"
  install_common_mocks "${mockbin}"
  prepare_archive_and_curl "${tmpdir}" "${mockbin}"

  rc=0
  run_warmup 1.11.3 3.13.5 1.10.4 4.18.1 \
    TEST_SBT_CALLS_FILE="${calls_file}" \
    MOCK_SBT_CREATE_LOCKS="true" \
    MOCK_SBT_FAIL_ON_CALL="${fail_on_call}" \
    MOCK_SBT_EXIT_CODE="${expected_rc}" \
    GALAXIO_WARMUP_DIR="warmup-project" \
    GALAXIO_MINIMAL_WARMUP_DIR="warmup-minimal" \
    GALAXIO_WARMUP_VALUES_FILE="warmup-values.yaml" \
    GALAXIO_TEMPLATE_NAME="gatling/scala-sbt" \
    GALAXIO_TEMPLATES_ARCHIVE_URL="https://example.invalid/templates-gatling.tar.gz" \
    GALAXIO_TEMPLATE_REGISTRY_DIR="warmup-registry" \
    GALAXIO_TEMPLATES_DIR="warmup-templates" || rc=$?

  [ "${rc}" -eq "${expected_rc}" ] || fail "${case_name}: expected exit ${expected_rc}, got ${rc}"
  assert_no_lock_files "${sbt_home}" "${coursier_cache}"
  assert_not_exists "${workdir}/warmup-project"
  assert_not_exists "${workdir}/warmup-minimal"
  assert_not_exists "${workdir}/warmup-values.yaml"
  assert_not_exists "${workdir}/warmup-registry"
  assert_not_exists "${workdir}/warmup-templates"

  rm -rf "${tmpdir}"
  trap - EXIT INT TERM
  printf 'PASS: %s\n' "${case_name}"
}

run_failure_with_existing_paths_lock_cleanup_case() {
  tmpdir="$(mktemp -d)"
  trap 'rm -rf "$tmpdir"' EXIT INT TERM

  mockbin="${tmpdir}/mockbin"
  workdir="${tmpdir}/work"
  sbt_home="${tmpdir}/sbt-home"
  coursier_cache="${tmpdir}/coursier-cache"
  log_file="${tmpdir}/commands.log"
  values_snapshot="${tmpdir}/warmup-values.snapshot"
  calls_file="${tmpdir}/sbt.calls"

  mkdir -p "${mockbin}" "${workdir}" "${sbt_home}" "${coursier_cache}"
  install_common_mocks "${mockbin}"
  prepare_archive_and_curl "${tmpdir}" "${mockbin}"

  mkdir -p "${workdir}/warmup-project" "${workdir}/warmup-minimal" "${workdir}/warmup-registry" "${workdir}/warmup-templates"
  printf 'keep me\n' >"${workdir}/warmup-project/existing.txt"
  printf 'keep me\n' >"${workdir}/warmup-values.yaml"

  rc=0
  run_warmup 1.11.3 3.13.5 1.10.4 4.18.1 \
    TEST_SBT_CALLS_FILE="${calls_file}" \
    MOCK_SBT_CREATE_LOCKS="true" \
    MOCK_SBT_FAIL_ON_CALL="1" \
    MOCK_SBT_EXIT_CODE="19" \
    GALAXIO_WARMUP_DIR="warmup-project" \
    GALAXIO_MINIMAL_WARMUP_DIR="warmup-minimal" \
    GALAXIO_WARMUP_VALUES_FILE="warmup-values.yaml" \
    GALAXIO_TEMPLATE_NAME="gatling/scala-sbt" \
    GALAXIO_TEMPLATES_ARCHIVE_URL="https://example.invalid/templates-gatling.tar.gz" \
    GALAXIO_TEMPLATE_REGISTRY_DIR="warmup-registry" \
    GALAXIO_TEMPLATES_DIR="warmup-templates" || rc=$?

  [ "${rc}" -eq 19 ] || fail "expected exit 19, got ${rc}"
  assert_no_lock_files "${sbt_home}" "${coursier_cache}"
  assert_exists "${workdir}/warmup-project/existing.txt"
  assert_file_equals "${workdir}/warmup-values.yaml" "keep me"
  tmp_values="$(find "${workdir}" -maxdepth 1 -name 'warmup-values.yaml.tmp.*')"
  [ -z "${tmp_values}" ] || fail "expected temp values file to be removed, found: ${tmp_values}"

  rm -rf "${tmpdir}"
  trap - EXIT INT TERM
  printf 'PASS: lock files and temp values file are cleaned up on failure when managed paths pre-exist\n'
}

run_curl_failure_cleanup_case() {
  tmpdir="$(mktemp -d)"
  trap 'rm -rf "$tmpdir"' EXIT INT TERM

  mockbin="${tmpdir}/mockbin"
  workdir="${tmpdir}/work"
  sbt_home="${tmpdir}/sbt-home"
  coursier_cache="${tmpdir}/coursier-cache"
  isolated_tmp="${tmpdir}/script-tmp"
  log_file="${tmpdir}/commands.log"
  values_snapshot="${tmpdir}/warmup-values.snapshot"

  mkdir -p "${mockbin}" "${workdir}" "${sbt_home}" "${coursier_cache}" "${isolated_tmp}"
  install_common_mocks "${mockbin}"
  prepare_archive_and_curl "${tmpdir}" "${mockbin}"

  rc=0
  run_warmup 1.11.3 3.13.5 1.10.4 4.18.1 \
    TMPDIR="${isolated_tmp}" \
    MOCK_CURL_FAIL_EXIT_CODE="22" \
    GALAXIO_WARMUP_DIR="warmup-project" \
    GALAXIO_MINIMAL_WARMUP_DIR="warmup-minimal" \
    GALAXIO_WARMUP_VALUES_FILE="warmup-values.yaml" \
    GALAXIO_TEMPLATE_NAME="gatling/scala-sbt" \
    GALAXIO_TEMPLATES_ARCHIVE_URL="https://example.invalid/templates-gatling.tar.gz" \
    GALAXIO_TEMPLATE_REGISTRY_DIR="warmup-registry" \
    GALAXIO_TEMPLATES_DIR="warmup-templates" || rc=$?

  [ "${rc}" -eq 22 ] || fail "expected exit 22 on curl failure, got ${rc}"
  assert_dir_empty "${isolated_tmp}"
  assert_no_lock_files "${sbt_home}" "${coursier_cache}"
  assert_not_exists "${workdir}/warmup-project"
  assert_not_exists "${workdir}/warmup-minimal"
  assert_not_exists "${workdir}/warmup-values.yaml"
  assert_not_exists "${workdir}/warmup-registry"
  assert_not_exists "${workdir}/warmup-templates"

  rm -rf "${tmpdir}"
  trap - EXIT INT TERM
  printf 'PASS: curl failure cleans up template archive temp file and tracked paths\n'
}

run_signal_during_second_sbt_case() {
  sig_name="$1"
  expected_rc="$2"

  tmpdir="$(mktemp -d)"
  trap 'rm -rf "$tmpdir"' EXIT INT TERM

  mockbin="${tmpdir}/mockbin"
  workdir="${tmpdir}/work"
  sbt_home="${tmpdir}/sbt-home"
  coursier_cache="${tmpdir}/coursier-cache"
  log_file="${tmpdir}/commands.log"
  values_snapshot="${tmpdir}/warmup-values.snapshot"
  calls_file="${tmpdir}/sbt.calls"
  started_file="${tmpdir}/sbt.started"
  pid_file="${tmpdir}/sbt.pid"

  mkdir -p "${mockbin}" "${workdir}" "${sbt_home}" "${coursier_cache}"
  install_common_mocks "${mockbin}"
  prepare_archive_and_curl "${tmpdir}" "${mockbin}"

  reset_sigint="false"
  if [ "${sig_name}" = "INT" ]; then
    reset_sigint="true"
  fi
  TEST_RESET_SIGINT="${reset_sigint}" run_warmup_exec 1.11.3 3.13.5 1.10.4 4.18.1 \
    TEST_SBT_CALLS_FILE="${calls_file}" \
    TEST_SBT_STARTED_FILE="${started_file}" \
    TEST_SBT_PID_FILE="${pid_file}" \
    MOCK_SBT_CREATE_LOCKS="true" \
    MOCK_SBT_SLEEP_ON_CALL="2" \
    MOCK_SBT_SLEEP_SECONDS="30" \
    GALAXIO_WARMUP_DIR="warmup-project" \
    GALAXIO_MINIMAL_WARMUP_DIR="warmup-minimal" \
    GALAXIO_WARMUP_VALUES_FILE="warmup-values.yaml" \
    GALAXIO_TEMPLATE_NAME="gatling/scala-sbt" \
    GALAXIO_TEMPLATES_ARCHIVE_URL="https://example.invalid/templates-gatling.tar.gz" \
    GALAXIO_TEMPLATE_REGISTRY_DIR="warmup-registry" \
    GALAXIO_TEMPLATES_DIR="warmup-templates" &
  warmup_pid=$!

  wait_for_marker "${started_file}" "2" "${warmup_pid}"
  sbt_pid="$(cat "${pid_file}")"

  kill -"${sig_name}" "${warmup_pid}" 2>/dev/null || true
  rc=0
  wait "${warmup_pid}" || rc=$?

  [ "${rc}" -eq "${expected_rc}" ] || fail "expected SIG${sig_name} exit code ${expected_rc}, got ${rc}"
  if kill -0 "${sbt_pid}" 2>/dev/null; then
    kill -KILL "${sbt_pid}" 2>/dev/null || true
    fail "expected sbt child process ${sbt_pid} to be terminated on SIG${sig_name}"
  fi
  assert_no_lock_files "${sbt_home}" "${coursier_cache}"
  assert_not_exists "${workdir}/warmup-project"
  assert_not_exists "${workdir}/warmup-minimal"
  assert_not_exists "${workdir}/warmup-values.yaml"
  assert_not_exists "${workdir}/warmup-registry"
  assert_not_exists "${workdir}/warmup-templates"

  rm -rf "${tmpdir}"
  trap - EXIT INT TERM
  printf 'PASS: SIG%s during second sbt cleans up child process, lock files, and all tracked paths\n' "${sig_name}"
}

run_sigterm_during_curl_case() {
  tmpdir="$(mktemp -d)"
  trap 'rm -rf "$tmpdir"' EXIT INT TERM

  mockbin="${tmpdir}/mockbin"
  workdir="${tmpdir}/work"
  sbt_home="${tmpdir}/sbt-home"
  coursier_cache="${tmpdir}/coursier-cache"
  isolated_tmp="${tmpdir}/script-tmp"
  log_file="${tmpdir}/commands.log"
  values_snapshot="${tmpdir}/warmup-values.snapshot"
  started_file="${tmpdir}/curl.started"
  pid_file="${tmpdir}/curl.pid"

  mkdir -p "${mockbin}" "${workdir}" "${sbt_home}" "${coursier_cache}" "${isolated_tmp}"
  install_common_mocks "${mockbin}"
  prepare_archive_and_curl "${tmpdir}" "${mockbin}"

  run_warmup_exec 1.11.3 3.13.5 1.10.4 4.18.1 \
    TMPDIR="${isolated_tmp}" \
    TEST_CURL_STARTED_FILE="${started_file}" \
    TEST_CURL_PID_FILE="${pid_file}" \
    MOCK_CURL_SLEEP_SECONDS="30" \
    GALAXIO_WARMUP_DIR="warmup-project" \
    GALAXIO_MINIMAL_WARMUP_DIR="warmup-minimal" \
    GALAXIO_WARMUP_VALUES_FILE="warmup-values.yaml" \
    GALAXIO_TEMPLATE_NAME="gatling/scala-sbt" \
    GALAXIO_TEMPLATES_ARCHIVE_URL="https://example.invalid/templates-gatling.tar.gz" \
    GALAXIO_TEMPLATE_REGISTRY_DIR="warmup-registry" \
    GALAXIO_TEMPLATES_DIR="warmup-templates" &
  warmup_pid=$!

  wait_for_marker "${started_file}" "started" "${warmup_pid}"
  curl_pid="$(cat "${pid_file}")"

  kill -TERM "${warmup_pid}" 2>/dev/null || true
  rc=0
  wait "${warmup_pid}" || rc=$?

  [ "${rc}" -eq 143 ] || fail "expected SIGTERM during curl exit code 143, got ${rc}"
  if kill -0 "${curl_pid}" 2>/dev/null; then
    kill -KILL "${curl_pid}" 2>/dev/null || true
    fail "expected curl child process ${curl_pid} to be terminated on SIGTERM"
  fi
  assert_dir_empty "${isolated_tmp}"
  assert_no_lock_files "${sbt_home}" "${coursier_cache}"
  assert_not_exists "${workdir}/warmup-project"
  assert_not_exists "${workdir}/warmup-minimal"
  assert_not_exists "${workdir}/warmup-values.yaml"
  assert_not_exists "${workdir}/warmup-registry"
  assert_not_exists "${workdir}/warmup-templates"

  rm -rf "${tmpdir}"
  trap - EXIT INT TERM
  printf 'PASS: SIGTERM during curl stops child process and cleans up temp archive and tracked paths\n'
}

run_spdx_header_case() {
  header='# SPDX-License-Identifier: Apache-2.0'
  [ "$(sed -n 1p "${SCRIPT}")" = '#!/usr/bin/env sh' ] || fail "expected the shebang of ${SCRIPT} to stay on line 1"
  [ "$(sed -n 2p "${SCRIPT}")" = "${header}" ] || fail "expected '${header}' on line 2 of ${SCRIPT}"
  printf 'PASS: FR-008: sbt-warmup.sh carries the SPDX header under its shebang\n'
}

run_pinned_default_ref_case() {
  tmpdir="$(mktemp -d)"
  trap 'rm -rf "$tmpdir"' EXIT INT TERM

  mockbin="${tmpdir}/mockbin"
  workdir="${tmpdir}/work"
  sbt_home="${tmpdir}/sbt-home"
  coursier_cache="${sbt_home}/coursier-cache"
  log_file="${tmpdir}/commands.log"
  values_snapshot="${tmpdir}/warmup-values.snapshot"

  mkdir -p "${mockbin}" "${workdir}" "${sbt_home}"
  install_common_mocks "${mockbin}"
  prepare_archive_and_curl "${tmpdir}" "${mockbin}"

  run_warmup 1.13.2 3.13.5 1.31.0 4.18.1 \
    GALAXIO_TEMPLATE_REGISTRY="" \
    GALAXIO_TEMPLATES_REF="" \
    GALAXIO_TEMPLATES_ARCHIVE_URL=""

  assert_file_contains "${log_file}" "https://github.com/galax-io/templates-gatling/archive/refs/tags/v0.17.1.tar.gz"
  if grep -F -- 'refs/heads/main' "${log_file}" >/dev/null 2>&1; then
    fail "expected pinned tag URL instead of refs/heads/main"
  fi

  rm -rf "${tmpdir}"
  trap - EXIT INT TERM
  printf 'PASS: default templates ref is pinned to tag v0.17.1\n'
}

run_case "local bootstrap defaults" "" "gatling/scala-sbt" "https://example.invalid/templates-gatling.tar.gz" "local:./warmup-registry"
run_case "custom registry and template" "local:/tmp/custom-registry" "custom/scala-sbt" "" "local:/tmp/custom-registry"
run_preserve_existing_paths_case
run_sbt_failure_cleanup_case "first sbt failure cleans lock files and tracked paths" 1 23
run_sbt_failure_cleanup_case "second sbt failure cleans lock files and tracked paths" 2 27
run_failure_with_existing_paths_lock_cleanup_case
run_curl_failure_cleanup_case
run_signal_during_second_sbt_case TERM 143
run_signal_during_second_sbt_case INT 130
run_sigterm_during_curl_case
run_pinned_default_ref_case
run_spdx_header_case
