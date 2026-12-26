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
mkdir -p "${mockbin}"
jq_path="$(command -v jq)" || fail "jq is not on PATH"
ln -s "${jq_path}" "${mockbin}/jq"

cat >"${mockbin}/buildctl" <<EOF
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "\$*" >> "${log_file}"
if [[ "\${1:-}" == "--addr" && "\${3:-}" == "debug" && "\${4:-}" == "workers" ]]; then
  exit 0
fi
printf '%s\n' "\$@" > "${args_file}"
if [[ "\${MOCK_BUILDCTL_FAIL:-false}" == "true" ]]; then
  exit 42
fi
EOF
chmod +x "${mockbin}/buildctl"

cat >"${mockbin}/docker" <<EOF
#!/usr/bin/env bash
set -euo pipefail
printf 'docker %s\n' "\$*" >> "${log_file}"
EOF
chmod +x "${mockbin}/docker"

cat >"${mockbin}/buildkitd" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "mock-buildkitd-diagnostic-line"
sleep 30
EOF
chmod +x "${mockbin}/buildkitd"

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

: >"${log_file}"
: >"${args_file}"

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

: >"${log_file}"
: >"${args_file}"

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

# Runs the helper with the variables of "$@" over a build that publishes nothing.
unpublished() {
  : >"${log_file}"
  : >"${args_file}"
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
      "$@" bash "${SCRIPT}"
  )
}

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

# DOCKER_LOAD=true exports type=docker tar and calls docker load -i.
unpublished DOCKER_LOAD='true'
assert_file_contains "${args_file}" "type=docker,name=docker.io/example/app:latest,dest="
assert_file_contains "${log_file}" "docker load -i "
if grep -F -- 'type=image' "${args_file}" >/dev/null; then
  fail "expected type=docker instead of type=image with DOCKER_LOAD=true"
fi
printf 'PASS: buildkit helper loads image into docker for DOCKER_LOAD=true\n'

# DOCKER_LOAD=true refuses PUSH_IMAGE=true.
if unpublished DOCKER_LOAD='true' PUSH_IMAGE='true' >/dev/null 2>&1; then
  fail "expected DOCKER_LOAD=true to be refused when PUSH_IMAGE=true"
fi
printf 'PASS: buildkit helper refuses DOCKER_LOAD=true when PUSH_IMAGE=true\n'

# OCI_LAYOUT_DIR + DOCKER_LOAD=true runs buildctl twice (OCI layout, then docker load) without exporting cache twice.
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

# When buildctl fails, buildkitd log is surfaced on stderr.
err_file="${tmpdir}/buildkit.stderr"
if unpublished MOCK_BUILDCTL_FAIL='true' >/dev/null 2>"${err_file}"; then
  fail "expected buildctl failure to fail buildkit-build.sh"
fi
assert_file_contains "${err_file}" "mock-buildkitd-diagnostic-line"
printf 'PASS: buildkit helper prints buildkitd log on buildctl failure\n'

# When running with BUILDKITD_USE_SUDO=true, cleanup terminates the daemon via sudo.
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

# METADATA_FILE passes --metadata-file to the primary buildctl build call.
meta_file="${tmpdir}/metadata.json"
unpublished METADATA_FILE="${meta_file}"
assert_file_contains "${args_file}" "--metadata-file"
assert_file_contains "${args_file}" "${meta_file}"
printf 'PASS: buildkit helper passes --metadata-file for METADATA_FILE\n'

# METRICS_FILE passes --progress=plain and parses DURATION_SECONDS, TOTAL_STEPS, CACHED_STEPS, CACHE_HIT_PCT.
cat >"${mockbin}/buildctl" <<EOF
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "\$*" >> "${log_file}"
if [[ "\${1:-}" == "--addr" && "\${3:-}" == "debug" && "\${4:-}" == "workers" ]]; then
  exit 0
fi
printf '%s\n' "\$@" > "${args_file}"
if [[ -n "\${MOCK_BUILDCTL_STDERR:-}" ]]; then
  printf '%s\n' "\${MOCK_BUILDCTL_STDERR}" >&2
fi
if [[ "\${MOCK_BUILDCTL_FAIL:-false}" == "true" ]]; then
  exit 42
fi
EOF
chmod +x "${mockbin}/buildctl"

metrics_file="${tmpdir}/metrics.env"
mock_stderr=$'#1 [internal] load build definition from Dockerfile\n#1 DONE 0.0s\n#2 [internal] load metadata for docker.io/library/debian\n#2 CACHED\n#3 [1/4] FROM debian\n#3 DONE 0.1s\n#4 [2/4] RUN apt-get update\n#4 CACHED\n#5 [3/4] COPY foo /bar\n#5 CACHED\n#6 [4/4] RUN echo ok\n#6 DONE 0.2s'
unpublished METRICS_FILE="${metrics_file}" MOCK_BUILDCTL_STDERR="${mock_stderr}"
assert_file_contains "${args_file}" "--progress=plain"
assert_file_contains "${metrics_file}" "TOTAL_STEPS=4"
assert_file_contains "${metrics_file}" "CACHED_STEPS=2"
assert_file_contains "${metrics_file}" "CACHE_HIT_PCT=50"
grep -qE '^DURATION_SECONDS=[0-9]+$' "${metrics_file}" || fail "expected integer DURATION_SECONDS in ${metrics_file}"
printf 'PASS: buildkit helper records duration and cache hit metrics for METRICS_FILE\n'

unpublished PLATFORMS='linux/amd64,linux/arm64'
assert_file_contains "${args_file}" "platform=linux/amd64,linux/arm64"
unpublished
if grep -F -- 'platform=' "${args_file}" >/dev/null; then
  fail "expected no platform option without PLATFORMS"
fi
printf 'PASS: buildkit helper builds the platforms of PLATFORMS\n'

spdx_header='# SPDX-License-Identifier: Apache-2.0'
[[ "$(sed -n 1p "${SCRIPT}")" == '#!/usr/bin/env bash' ]] || fail "expected the shebang of ${SCRIPT} to stay on line 1"
[[ "$(sed -n 2p "${SCRIPT}")" == "${spdx_header}" ]] || fail "expected '${spdx_header}' on line 2 of ${SCRIPT}"
[[ -x "${SCRIPT}" ]] || fail "expected ${SCRIPT} to stay executable"

printf 'PASS: FR-008: buildkit helper carries the SPDX header under its shebang\n'
