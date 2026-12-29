#!/usr/bin/env bash

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
SCRIPT="${REPO_ROOT}/.github/scripts/buildkit-build.sh"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

assert_file_contains() {
  local file="$1"
  local pattern="$2"
  grep -F -- "$pattern" "$file" >/dev/null 2>&1 || fail "expected '$pattern' in $file"
}

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT INT TERM

mockbin="${tmpdir}/mockbin"
log_file="${tmpdir}/commands.log"
args_file="${tmpdir}/build.args"
retry_state="${tmpdir}/retry.count"
daemon_starts_file="${tmpdir}/daemon.starts"
daemon_pid_file="${tmpdir}/daemon.pid"
build_started_file="${tmpdir}/build.started"
mkdir -p "${mockbin}"
jq_path="$(command -v jq)" || fail "jq is not on PATH"
ln -s "${jq_path}" "${mockbin}/jq"

cat >"${mockbin}/buildctl" <<EOF
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "\$*" >> "${log_file}"
if [[ "\${1:-}" == "--addr" && "\${3:-}" == "debug" && "\${4:-}" == "workers" ]]; then
  if [[ "\${MOCK_WORKERS_FAIL_WHEN_DAEMON_DEAD:-false}" == "true" && -f "${daemon_pid_file}" ]]; then
    pid="\$(cat "${daemon_pid_file}")"
    stat_out="\$(ps -o stat= -p "\${pid}" 2>/dev/null || true)"
    stat_out="\${stat_out#"\${stat_out%%[![:space:]]*}"}"
    if [[ -z "\${stat_out}" || "\${stat_out}" == Z* ]]; then
      exit 1
    fi
  fi
  exit 0
fi
printf '%s\n' "\$@" > "${args_file}"
printf 'started\n' >> "${build_started_file}"
count=0
if [[ -f "${retry_state}" ]]; then
  count="\$(cat "${retry_state}")"
fi
count="\$((count + 1))"
printf '%s' "\${count}" > "${retry_state}"
if [[ -n "\${MOCK_BUILDCTL_SLEEP:-}" ]]; then
  sleep "\${MOCK_BUILDCTL_SLEEP}"
fi
if [[ "\${MOCK_KILL_DAEMON_ON_ATTEMPT:-0}" -eq "\${count}" && -f "${daemon_pid_file}" ]]; then
  kill -KILL "\$(cat "${daemon_pid_file}")" 2>/dev/null || true
  sleep 0.1
fi
if [[ "\${MOCK_BUILDCTL_FAIL:-false}" == "true" || "\${count}" -le "\${MOCK_FAIL_COUNT:-0}" ]]; then
  if [[ -n "\${MOCK_BUILDCTL_FAIL_STDERR:-}" ]]; then
    printf '%s\n' "\${MOCK_BUILDCTL_FAIL_STDERR}" >&2
  fi
  exit 42
fi
if [[ -n "\${MOCK_BUILDCTL_STDERR:-}" ]]; then
  printf '%s\n' "\${MOCK_BUILDCTL_STDERR}" >&2
fi
EOF
chmod +x "${mockbin}/buildctl"

cat >"${mockbin}/docker" <<EOF
#!/usr/bin/env bash
set -euo pipefail
printf 'docker %s\n' "\$*" >> "${log_file}"
EOF
chmod +x "${mockbin}/docker"

cat >"${mockbin}/buildkitd" <<EOF
#!/usr/bin/env bash
set -euo pipefail
printf 'start\n' >> "${daemon_starts_file}"
printf '%s' "\$\$" > "${daemon_pid_file}"
if [[ "\${MOCK_BUILDKITD_SILENT:-false}" != "true" ]]; then
  echo "mock-buildkitd-diagnostic-line"
fi
sleep 30
EOF
chmod +x "${mockbin}/buildkitd"

reset_state() {
  : >"${log_file}"
  : >"${args_file}"
  rm -f "${retry_state}" "${daemon_starts_file}" "${daemon_pid_file}" "${build_started_file}"
}

# Runs the helper with the variables of "$@" over a build that publishes nothing.
unpublished() {
  reset_state
  (
    cd "${REPO_ROOT}"
    env PATH="${mockbin}:/usr/bin:/bin" \
      IMAGE_NAME='docker.io/example/app' \
      IMAGE_TAGS='latest' \
      DOCKERFILE_PATH='Dockerfile' \
      CACHE_REF='docker.io/example/cache:app' \
      BUILDKITD_BIN="${mockbin}/buildkitd" \
      BUILDKITD_USE_SUDO='false' \
      BUILDKIT_ADDR='tcp://127.0.0.1:1234' \
      PUSH_IMAGE='false' \
      CACHE_EXPORT='false' \
      BUILDCTL_RETRY_DELAY='0' \
      "$@" bash "${SCRIPT}"
  )
}

reset_state
(
  cd "${REPO_ROOT}"
  PATH="${mockbin}:/usr/bin:/bin" \
    IMAGE_NAME='docker.io/example/app' \
    IMAGE_TAGS=$'latest\n0.1.0\nv0.1.0' \
    DOCKERFILE_PATH='Dockerfile' \
    CACHE_REF='docker.io/example/cache:app' \
    BUILDKITD_BIN="${mockbin}/buildkitd" \
    BUILDKITD_USE_SUDO='false' \
    BUILDKIT_ADDR='tcp://127.0.0.1:1234' \
    bash "${SCRIPT}"
)

assert_file_contains "${log_file}" "--addr tcp://127.0.0.1:1234 debug workers"
assert_file_contains "${args_file}" "--addr"
assert_file_contains "${args_file}" "build"
assert_file_contains "${args_file}" "type=image,\"name=docker.io/example/app:latest,docker.io/example/app:0.1.0,docker.io/example/app:v0.1.0\",oci-mediatypes=true,name-canonical=true,push=true"

printf 'PASS: buildkit helper multi-tag output\n'

reset_state
(
  cd "${REPO_ROOT}"
  PATH="${mockbin}:/usr/bin:/bin" \
    IMAGE_NAME='docker.io/example/app' \
    IMAGE_TAGS='latest' \
    DOCKERFILE_PATH='Dockerfile' \
    CACHE_REF='docker.io/example/cache:app' \
    BUILDKITD_BIN="${mockbin}/buildkitd" \
    BUILDKITD_USE_SUDO='false' \
    BUILDKIT_ADDR='tcp://127.0.0.1:1234' \
    PUSH_IMAGE='false' \
    bash "${SCRIPT}"
)

assert_file_contains "${args_file}" "push=false"
assert_file_contains "${args_file}" "--export-cache"
printf 'PASS: buildkit helper respects PUSH_IMAGE=false\n'

reset_state
(
  cd "${REPO_ROOT}"
  PATH="${mockbin}:/usr/bin:/bin" \
    IMAGE_NAME='docker.io/example/app' \
    IMAGE_TAGS='latest' \
    DOCKERFILE_PATH='Dockerfile' \
    CACHE_REF='docker.io/example/cache:app' \
    BUILDKITD_BIN="${mockbin}/buildkitd" \
    BUILDKITD_USE_SUDO='false' \
    BUILDKIT_ADDR='tcp://127.0.0.1:1234' \
    PUSH_IMAGE='false' \
    CACHE_EXPORT='false' \
    bash "${SCRIPT}"
)

assert_file_contains "${args_file}" "type=registry,ref=docker.io/example/cache:app"
if grep -F -- '--export-cache' "${args_file}" >/dev/null; then
  fail "expected no cache export with CACHE_EXPORT=false"
fi

printf 'PASS: buildkit helper writes nothing to the registry with PUSH_IMAGE=false and CACHE_EXPORT=false\n'

layout="${tmpdir}/parent-oci"
unpublished OCI_LAYOUT_DIR="${layout}"
assert_file_contains "${args_file}" "type=oci,dest=${layout},tar=false"
if grep -F -- 'type=image' "${args_file}" >/dev/null; then
  fail "expected an OCI layout instead of an image"
fi

printf 'PASS: buildkit helper writes an OCI layout for OCI_LAYOUT_DIR\n'

if unpublished OCI_LAYOUT_DIR="${layout}" PUSH_IMAGE='true' >/dev/null 2>&1; then
  fail "expected OCI_LAYOUT_DIR to be refused for a build that pushes"
fi

printf 'PASS: buildkit helper refuses OCI_LAYOUT_DIR for a build that pushes\n'

mkdir -p "${layout}"
printf '{"schemaVersion":2,"manifests":[{"digest":"sha256:%064d"}]}\n' 7 >"${layout}/index.json"
unpublished OCI_CONTEXT="parent=${layout}"
assert_file_contains "${args_file}" "--oci-layout"
assert_file_contains "${args_file}" "parent=${layout}"
assert_file_contains "${args_file}" "context:parent=oci-layout://parent@sha256:$(printf '%064d' 7)"

printf 'PASS: buildkit helper takes a FROM from an OCI layout for OCI_CONTEXT\n'

printf '{"schemaVersion":2,"manifests":[]}\n' >"${layout}/index.json"
if unpublished OCI_CONTEXT="parent=${layout}" >/dev/null 2>&1; then
  fail "expected a layout with no image to be refused"
fi
[[ ! -s "${args_file}" ]] || fail "expected no build on a layout with no image"

printf 'PASS: buildkit helper refuses an OCI layout with no image\n'

unpublished DOCKER_LOAD='true'
assert_file_contains "${args_file}" "type=docker,name=docker.io/example/app:latest,dest="
assert_file_contains "${log_file}" "docker load -i "
if grep -F -- 'type=image' "${args_file}" >/dev/null; then
  fail "expected type=docker instead of type=image with DOCKER_LOAD=true"
fi
printf 'PASS: buildkit helper loads image into docker for DOCKER_LOAD=true\n'

if unpublished DOCKER_LOAD='true' PUSH_IMAGE='true' >/dev/null 2>&1; then
  fail "expected DOCKER_LOAD=true to be refused when PUSH_IMAGE=true"
fi
printf 'PASS: buildkit helper refuses DOCKER_LOAD=true when PUSH_IMAGE=true\n'

both_layout="${tmpdir}/both-oci"
unpublished OCI_LAYOUT_DIR="${both_layout}" DOCKER_LOAD='true' CACHE_EXPORT='true'
build_calls="$(grep -c ' build --frontend=dockerfile.v0 ' "${log_file}")"
[[ "${build_calls}" -eq 2 ]] || fail "expected 2 buildctl build calls for OCI_LAYOUT_DIR + DOCKER_LOAD, got ${build_calls}"
assert_file_contains "${log_file}" "type=oci,dest=${both_layout},tar=false"
assert_file_contains "${log_file}" "type=docker,name=docker.io/example/app:latest,dest="
assert_file_contains "${log_file}" "docker load -i "
export_calls="$(grep -c -- '--export-cache' "${log_file}")"
[[ "${export_calls}" -eq 1 ]] || fail "expected --export-cache only on the first buildctl call, got ${export_calls}"
printf 'PASS: buildkit helper writes OCI layout and loads docker tar without double cache export\n'

err_file="${tmpdir}/buildkit.stderr"
rc=0
unpublished MOCK_BUILDCTL_FAIL='true' >/dev/null 2>"${err_file}" || rc=$?
[[ "${rc}" -eq 42 ]] || fail "expected exit code 42 on buildctl failure, got ${rc}"
assert_file_contains "${err_file}" "mock-buildkitd-diagnostic-line"
printf 'PASS: buildkit helper prints buildkitd log and propagates exit code on buildctl failure\n'

sudo_log="${tmpdir}/sudo.log"
cat >"${mockbin}/sudo" <<EOF
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "\$*" >> "${sudo_log}"
if [[ "\${1:-}" == "kill" || "\${1:-}" == "pkill" ]]; then
  exit 0
fi
if [[ "\${1:-}" == "-E" ]]; then
  shift
fi
exec "\$@"
EOF
chmod +x "${mockbin}/sudo"
: >"${sudo_log}"
unpublished BUILDKITD_USE_SUDO='true'
assert_file_contains "${sudo_log}" "-E ${mockbin}/buildkitd"
assert_file_contains "${sudo_log}" "kill "
printf 'PASS: buildkit helper stops sudo-launched buildkitd with sudo kill\n'

meta_file="${tmpdir}/metadata.json"
unpublished METADATA_FILE="${meta_file}"
assert_file_contains "${args_file}" "--metadata-file"
assert_file_contains "${args_file}" "${meta_file}"
printf 'PASS: buildkit helper passes --metadata-file for METADATA_FILE\n'

metrics_file="${tmpdir}/metrics.env"
mock_stderr=$'#1 [internal] load build definition from Dockerfile\n#1 DONE 0.0s\n#2 [internal] load metadata for docker.io/library/debian\n#2 CACHED\n#3 [1/4] FROM debian\n#3 DONE 0.1s\n#4 [2/4] RUN apt-get update\n#4 CACHED\n#5 [3/4] COPY foo /bar\n#5 CACHED\n#6 [4/4] RUN echo ok\n#6 DONE 0.2s'
unpublished METRICS_FILE="${metrics_file}" MOCK_BUILDCTL_STDERR="${mock_stderr}"
assert_file_contains "${args_file}" "--progress=plain"
assert_file_contains "${metrics_file}" "TOTAL_STEPS=4"
assert_file_contains "${metrics_file}" "CACHED_STEPS=2"
assert_file_contains "${metrics_file}" "CACHE_HIT_PCT=50"
grep -qE '^DURATION_SECONDS=[0-9]+$' "${metrics_file}" || fail "expected integer DURATION_SECONDS in ${metrics_file}"
printf 'PASS: buildkit helper records duration and cache hit metrics for METRICS_FILE\n'

retry_metrics_file="${tmpdir}/retry-metrics.env"
fail_stderr=$'#1 [internal] load build definition from Dockerfile\n#1 DONE 0.0s\n#3 [1/4] FROM debian\n#3 CACHED\n#4 [2/4] RUN apt-get update\n#4 DONE 0.4s\nERROR: failed to receive status'
retry_err="${tmpdir}/retry-metrics.stderr"
unpublished METRICS_FILE="${retry_metrics_file}" MOCK_FAIL_COUNT='1' MOCK_BUILDCTL_FAIL_STDERR="${fail_stderr}" MOCK_BUILDCTL_STDERR="${mock_stderr}" >/dev/null 2>"${retry_err}"
assert_file_contains "${retry_metrics_file}" "TOTAL_STEPS=4"
assert_file_contains "${retry_metrics_file}" "CACHED_STEPS=1"
assert_file_contains "${retry_metrics_file}" "CACHE_HIT_PCT=25"
grep -qE '^DURATION_SECONDS=[0-9]+$' "${retry_metrics_file}" || fail "expected integer DURATION_SECONDS in ${retry_metrics_file}"
printf 'PASS: buildkit helper does not inflate CACHED_STEPS after a retry with METRICS_FILE\n'

unpublished PLATFORMS='linux/amd64,linux/arm64'
assert_file_contains "${args_file}" "platform=linux/amd64,linux/arm64"
unpublished
if grep -F -- 'platform=' "${args_file}" >/dev/null; then
  fail "expected no platform option without PLATFORMS"
fi
printf 'PASS: buildkit helper builds the platforms of PLATFORMS\n'

ok_err="${tmpdir}/ok.stderr"
unpublished >/dev/null 2>"${ok_err}"
assert_file_contains "${ok_err}" "=== buildkitd log ==="
assert_file_contains "${ok_err}" "mock-buildkitd-diagnostic-line"
assert_file_contains "${ok_err}" "=== end buildkitd log ==="
printf 'PASS: buildkit helper prints buildkitd log on success\n'

silent_err="${tmpdir}/silent.stderr"
unpublished MOCK_BUILDKITD_SILENT='true' >/dev/null 2>"${silent_err}"
assert_file_contains "${silent_err}" "=== buildkitd log ==="
assert_file_contains "${silent_err}" "(empty)"
assert_file_contains "${silent_err}" "=== end buildkitd log ==="
printf 'PASS: buildkit helper marks empty buildkitd log explicitly\n'

retry_err="${tmpdir}/retry.stderr"
unpublished MOCK_FAIL_COUNT='1' >/dev/null 2>"${retry_err}"
build_calls="$(grep -c -- ' build ' "${log_file}")"
[[ "${build_calls}" -eq 2 ]] || fail "expected 2 buildctl build calls on transient failure, got ${build_calls}"
assert_file_contains "${retry_err}" "retrying"
printf 'PASS: buildkit helper retries transient buildctl failure and succeeds\n'

crash_err="${tmpdir}/crash.stderr"
unpublished MOCK_FAIL_COUNT='1' MOCK_KILL_DAEMON_ON_ATTEMPT='1' MOCK_WORKERS_FAIL_WHEN_DAEMON_DEAD='true' >/dev/null 2>"${crash_err}"
build_calls="$(grep -c -- ' build ' "${log_file}")"
[[ "${build_calls}" -eq 2 ]] || fail "expected 2 buildctl build calls on daemon crash recovery, got ${build_calls}"
daemon_starts="$(grep -c -- 'start' "${daemon_starts_file}")"
[[ "${daemon_starts}" -eq 2 ]] || fail "expected buildkitd to be started twice on crash recovery, got ${daemon_starts}"
assert_file_contains "${crash_err}" "buildkitd exited unexpectedly"
assert_file_contains "${crash_err}" "restarting daemon"
log_markers="$(grep -cF -- '=== buildkitd log ===' "${crash_err}")"
[[ "${log_markers}" -eq 1 ]] || fail "expected buildkitd log header once after restart, got ${log_markers}"
printf 'PASS: buildkit helper restarts dead buildkitd before retrying\n'

dockerfile_err="${tmpdir}/dockerfile.stderr"
rc=0
unpublished MOCK_BUILDCTL_FAIL='true' MOCK_BUILDCTL_FAIL_STDERR='ERROR: failed to solve: process "/bin/sh -c false" did not complete successfully: exit code: 1' >/dev/null 2>"${dockerfile_err}" || rc=$?
[[ "${rc}" -eq 42 ]] || fail "expected exit code 42 on Dockerfile build error, got ${rc}"
build_calls="$(grep -c -- ' build ' "${log_file}")"
[[ "${build_calls}" -eq 1 ]] || fail "expected 1 buildctl build call on deterministic Dockerfile error, got ${build_calls}"
assert_file_contains "${dockerfile_err}" "Dockerfile build error"
assert_file_contains "${dockerfile_err}" "not retrying"
printf 'PASS: buildkit helper fails fast on deterministic Dockerfile build error\n'

exhaust_err="${tmpdir}/exhaust.stderr"
rc=0
unpublished MOCK_FAIL_COUNT='10' >/dev/null 2>"${exhaust_err}" || rc=$?
[[ "${rc}" -eq 42 ]] || fail "expected exit code 42 on exhausted retries, got ${rc}"
build_calls="$(grep -c -- ' build ' "${log_file}")"
[[ "${build_calls}" -eq 3 ]] || fail "expected 3 buildctl build calls by default, got ${build_calls}"
assert_file_contains "${exhaust_err}" "buildctl failed after 3 attempt(s) (exit 42;"
assert_file_contains "${exhaust_err}" "=== buildkitd log ==="
assert_file_contains "${exhaust_err}" "mock-buildkitd-diagnostic-line"
log_markers="$(grep -cF -- '=== buildkitd log ===' "${exhaust_err}")"
[[ "${log_markers}" -eq 1 ]] || fail "expected buildkitd log header once, got ${log_markers}"
printf 'PASS: buildkit helper stops after 3 attempts by default, propagates exit code, and prints buildkitd log once\n'

custom_err="${tmpdir}/custom.stderr"
rc=0
unpublished MOCK_FAIL_COUNT='10' BUILDCTL_MAX_ATTEMPTS='2' >/dev/null 2>"${custom_err}" || rc=$?
[[ "${rc}" -eq 42 ]] || fail "expected exit code 42 with BUILDCTL_MAX_ATTEMPTS=2, got ${rc}"
build_calls="$(grep -c -- ' build ' "${log_file}")"
[[ "${build_calls}" -eq 2 ]] || fail "expected 2 buildctl build calls with BUILDCTL_MAX_ATTEMPTS=2, got ${build_calls}"
assert_file_contains "${custom_err}" "buildctl failed after 2 attempt(s) (exit 42;"
printf 'PASS: buildkit helper respects BUILDCTL_MAX_ATTEMPTS\n'

reset_state
term_err="${tmpdir}/term.stderr"
(
  cd "${REPO_ROOT}"
  env PATH="${mockbin}:/usr/bin:/bin" \
    IMAGE_NAME='docker.io/example/app' \
    IMAGE_TAGS='latest' \
    DOCKERFILE_PATH='Dockerfile' \
    CACHE_REF='docker.io/example/cache:app' \
    BUILDKITD_BIN="${mockbin}/buildkitd" \
    BUILDKITD_USE_SUDO='false' \
    BUILDKIT_ADDR='tcp://127.0.0.1:1234' \
    PUSH_IMAGE='false' \
    CACHE_EXPORT='false' \
    BUILDCTL_RETRY_DELAY='0' \
    MOCK_BUILDCTL_FAIL='true' \
    MOCK_BUILDCTL_SLEEP='0.3' \
    bash "${SCRIPT}"
) >/dev/null 2>"${term_err}" &
runner_pid=$!
for _ in $(seq 1 50); do
  if [[ -s "${build_started_file}" ]]; then
    break
  fi
  sleep 0.02
done
[[ -s "${build_started_file}" ]] || fail "expected mock buildctl to start before SIGTERM"
kill -TERM "${runner_pid}" 2>/dev/null || true
rc=0
wait "${runner_pid}" || rc=$?
[[ "${rc}" -eq 143 ]] || fail "expected SIGTERM exit code 143, got ${rc}"
build_calls="$(grep -c -- ' build ' "${log_file}")"
[[ "${build_calls}" -eq 1 ]] || fail "expected no retries after SIGTERM, got ${build_calls} buildctl calls"
printf 'PASS: buildkit helper stops retrying immediately on SIGTERM\n'

if unpublished BUILDCTL_MAX_ATTEMPTS='0' >/dev/null 2>&1; then
  fail "expected BUILDCTL_MAX_ATTEMPTS=0 to be rejected"
fi
[[ ! -s "${log_file}" ]] || fail "expected no buildctl calls with invalid BUILDCTL_MAX_ATTEMPTS=0"
printf 'PASS: buildkit helper rejects invalid BUILDCTL_MAX_ATTEMPTS=0\n'

for bad_delay in '-1' 'abc' '08'; do
  if unpublished BUILDCTL_RETRY_DELAY="${bad_delay}" >/dev/null 2>&1; then
    fail "expected BUILDCTL_RETRY_DELAY=${bad_delay} to be rejected"
  fi
  [[ ! -s "${log_file}" ]] || fail "expected no buildctl calls with invalid BUILDCTL_RETRY_DELAY=${bad_delay}"
done
printf 'PASS: buildkit helper rejects invalid BUILDCTL_RETRY_DELAY values\n'

spdx_header='# SPDX-License-Identifier: Apache-2.0'
[[ "$(sed -n 1p "${SCRIPT}")" == '#!/usr/bin/env bash' ]] || fail "expected the shebang of ${SCRIPT} to stay on line 1"
[[ "$(sed -n 2p "${SCRIPT}")" == "${spdx_header}" ]] || fail "expected '${spdx_header}' on line 2 of ${SCRIPT}"
[[ -x "${SCRIPT}" ]] || fail "expected ${SCRIPT} to stay executable"

printf 'PASS: FR-008: buildkit helper carries the SPDX header under its shebang\n'
