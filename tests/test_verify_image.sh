#!/usr/bin/env bash

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
SCRIPT="${REPO_ROOT}/.github/scripts/verify-image.sh"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

assert_file_contains() {
  local file="$1"
  local pattern="$2"
  grep -F -- "$pattern" "$file" >/dev/null 2>&1 || fail "expected '$pattern' in $file (got: $(cat "$file"))"
}

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT INT TERM

mockbin="${tmpdir}/mockbin"
mkdir -p "${mockbin}"
# jq may be anywhere on PATH; the script under test gets only the system directories.
ln -s "$(command -v jq)" "${mockbin}/jq"

cat >"${mockbin}/docker" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "${MOCK_UID:-65532}"
EOF
chmod +x "${mockbin}/docker"

budgets="${tmpdir}/budgets.env"
cat >"${budgets}" <<'EOF'
MAX_COMPRESSED_MB_BASE_JDK=100
MAX_LAYERS_BASE_JDK=3
MIN_CACHE_HIT_PCT_BASE_JDK=50
EOF

# Build a minimal OCI layout directory with configurable user and layer sizes.
make_oci_layout() {
  local dir="$1"
  local user="$2"
  shift 2
  local sizes=("$@")

  rm -rf "${dir}"
  mkdir -p "${dir}/blobs/sha256"

  local cfg_hash
  cfg_hash="$(printf '%064d' 1)"
  printf '{"config":{"User":"%s"}}\n' "${user}" >"${dir}/blobs/sha256/${cfg_hash}"

  local layers_json=""
  local i=0
  local sz
  for sz in "${sizes[@]}"; do
    if [[ "${i}" -gt 0 ]]; then
      layers_json+=","
    fi
    layers_json+="{\"digest\":\"sha256:$(printf '%064d' $((i + 10)))\",\"size\":${sz}}"
    i=$((i + 1))
  done

  local manifest_hash
  manifest_hash="$(printf '%064d' 2)"
  printf '{"schemaVersion":2,"config":{"digest":"sha256:%s"},"layers":[%s]}\n' \
    "${cfg_hash}" "${layers_json}" >"${dir}/blobs/sha256/${manifest_hash}"

  printf '{"schemaVersion":2,"manifests":[{"digest":"sha256:%s"}]}\n' \
    "${manifest_hash}" >"${dir}/index.json"
}

run_verify() {
  local out="$1"
  local err="$2"
  shift 2
  local rc=0
  env PATH="${mockbin}:/usr/bin:/bin" \
    BUDGETS_FILE="${budgets}" \
    "$@" bash "${SCRIPT}" >"${out}" 2>"${err}" || rc=$?
  return "${rc}"
}

out="${tmpdir}/stdout"
err="${tmpdir}/stderr"
summary="${tmpdir}/summary.md"
metrics="${tmpdir}/metrics.env"
oci="${tmpdir}/oci"

# 1. Passing case with metrics and summary table.
make_oci_layout "${oci}" "nonroot:nonroot" 52428800 10485760
cat >"${metrics}" <<'EOF'
DURATION_SECONDS=12
TOTAL_STEPS=10
CACHED_STEPS=8
CACHE_HIT_PCT=80
EOF
: >"${summary}"
run_verify "${out}" "${err}" \
  IMAGE_REF="galaxioteam/base-jdk:21-local" \
  IMAGE_ROLE="base-jdk" \
  OCI_LAYOUT_DIR="${oci}" \
  BUILD_METRICS_FILE="${metrics}" \
  GITHUB_STEP_SUMMARY="${summary}"
assert_file_contains "${summary}" "| Image | UID | Compressed (MB) | Budget (MB) | Layers | Max Layers | Cache Hits | Duration |"
assert_file_contains "${summary}" "| \`galaxioteam/base-jdk:21-local\` | \`65532\` | 60 | 100 | 2 | 3 | 8/10 (80%) | 12s |"
[[ "$(grep -c '^| Image |' "${summary}")" -eq 1 ]] || fail "expected summary header once"
if grep -F '::warning::' "${out}" "${err}" >/dev/null 2>&1; then
  fail "did not expect cache warning on 80% hit rate"
fi
printf 'PASS: verify-image.sh passes valid image and writes summary row\n'

# 2. Second row appends without duplicating header.
run_verify "${out}" "${err}" \
  IMAGE_REF="galaxioteam/base-jdk:17-local" \
  IMAGE_ROLE="base-jdk" \
  OCI_LAYOUT_DIR="${oci}" \
  BUILD_METRICS_FILE="${metrics}" \
  GITHUB_STEP_SUMMARY="${summary}"
[[ "$(grep -c '^| Image |' "${summary}")" -eq 1 ]] || fail "expected summary header not to duplicate"
assert_file_contains "${summary}" "| \`galaxioteam/base-jdk:17-local\` |"
printf 'PASS: verify-image.sh appends summary rows without duplicating header\n'

# 3. Numeric UID user in OCI config (65532 and 65532:65532) passes.
for u in nonroot nonroot:nonroot 65532 65532:65532; do
  make_oci_layout "${oci}" "${u}" 1048576
  run_verify "${out}" "${err}" \
    IMAGE_REF="galaxioteam/base-jdk:21-local" \
    IMAGE_ROLE="base-jdk" \
    OCI_LAYOUT_DIR="${oci}"
done
printf 'PASS: verify-image.sh accepts nonroot and 65532 OCI config users\n'

# 4. Wrong runtime UID fails.
if run_verify "${out}" "${err}" \
  MOCK_UID="0" \
  IMAGE_REF="galaxioteam/base-jdk:21-local" \
  IMAGE_ROLE="base-jdk" \
  OCI_LAYOUT_DIR="${oci}"; then
  fail "expected runtime UID 0 to fail"
fi
assert_file_contains "${err}" "expected UID 65532"
printf 'PASS: verify-image.sh rejects non-65532 runtime UID\n'

# 5. Root or empty OCI config.User fails.
for bad_user in "" "root" "root:root" "1000:1000"; do
  make_oci_layout "${oci}" "${bad_user}" 1048576
  if run_verify "${out}" "${err}" \
    IMAGE_REF="galaxioteam/base-jdk:21-local" \
    IMAGE_ROLE="base-jdk" \
    OCI_LAYOUT_DIR="${oci}"; then
    fail "expected OCI config.User='${bad_user}' to fail"
  fi
  assert_file_contains "${err}" "OCI config.User"
done
printf 'PASS: verify-image.sh rejects root or empty OCI config.User\n'

# 6. Over-budget compressed size fails (105 MB > 100 MB).
make_oci_layout "${oci}" "65532:65532" 110100480
if run_verify "${out}" "${err}" \
  IMAGE_REF="galaxioteam/base-jdk:21-local" \
  IMAGE_ROLE="base-jdk" \
  OCI_LAYOUT_DIR="${oci}"; then
  fail "expected over-budget size to fail"
fi
assert_file_contains "${err}" "exceeds budget"
printf 'PASS: verify-image.sh rejects compressed size over budget\n'

# 7. Over-budget layer count fails (4 > 3).
make_oci_layout "${oci}" "65532:65532" 1048576 1048576 1048576 1048576
if run_verify "${out}" "${err}" \
  IMAGE_REF="galaxioteam/base-jdk:21-local" \
  IMAGE_ROLE="base-jdk" \
  OCI_LAYOUT_DIR="${oci}"; then
  fail "expected over-budget layer count to fail"
fi
assert_file_contains "${err}" "layer count"
printf 'PASS: verify-image.sh rejects layer count over budget\n'

# 8. Low cache hit rate emits warning without failing.
make_oci_layout "${oci}" "65532:65532" 10485760
cat >"${metrics}" <<'EOF'
DURATION_SECONDS=45
TOTAL_STEPS=10
CACHED_STEPS=3
CACHE_HIT_PCT=30
EOF
: >"${summary}"
run_verify "${out}" "${err}" \
  IMAGE_REF="galaxioteam/base-jdk:21-local" \
  IMAGE_ROLE="base-jdk" \
  OCI_LAYOUT_DIR="${oci}" \
  BUILD_METRICS_FILE="${metrics}" \
  GITHUB_STEP_SUMMARY="${summary}"
assert_file_contains "${err}" "::warning::BuildKit cache hit rate for galaxioteam/base-jdk:21-local is 30% (3/10), below threshold 50%"
assert_file_contains "${summary}" "3/10 (30%)"
printf 'PASS: verify-image.sh warns on low cache hit rate and records metrics\n'

# 9. SPDX header and executable bit.
spdx_header='# SPDX-License-Identifier: Apache-2.0'
[[ "$(sed -n 1p "${SCRIPT}")" == '#!/usr/bin/env bash' ]] || fail "expected shebang on line 1 of ${SCRIPT}"
[[ "$(sed -n 2p "${SCRIPT}")" == "${spdx_header}" ]] || fail "expected SPDX header on line 2 of ${SCRIPT}"
[[ -x "${SCRIPT}" ]] || fail "expected ${SCRIPT} to be executable"
printf 'PASS: verify-image.sh carries SPDX header and is executable\n'
