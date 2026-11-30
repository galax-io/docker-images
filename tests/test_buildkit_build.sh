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

cat >"${mockbin}/buildctl" <<EOF
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "\$*" >> "${log_file}"
if [[ "\${1:-}" == "--addr" && "\${3:-}" == "debug" && "\${4:-}" == "workers" ]]; then
  exit 0
fi
printf '%s\n' "\$@" > "${args_file}"
EOF
chmod +x "${mockbin}/buildctl"

cat >"${mockbin}/buildkitd" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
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
    BUILDKIT_ADDR='tcp://127.0.0.1:1234' \
    PUSH_IMAGE='false' \
    bash "${SCRIPT}"
)

assert_file_contains "${args_file}" "push=false"

printf 'PASS: buildkit helper respects PUSH_IMAGE=false\n'
assert_file_contains "${args_file}" "--export-cache"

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

spdx_header='# SPDX-License-Identifier: Apache-2.0'
[[ "$(sed -n 1p "${SCRIPT}")" == '#!/usr/bin/env bash' ]] || fail "expected the shebang of ${SCRIPT} to stay on line 1"
[[ "$(sed -n 2p "${SCRIPT}")" == "${spdx_header}" ]] || fail "expected '${spdx_header}' on line 2 of ${SCRIPT}"
[[ -x "${SCRIPT}" ]] || fail "expected ${SCRIPT} to stay executable"

printf 'PASS: FR-008: buildkit helper carries the SPDX header under its shebang\n'
