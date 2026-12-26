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
EOF
  chmod +x "${mockbin}/sbt"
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
  log_file="${tmpdir}/commands.log"
  values_snapshot="${tmpdir}/warmup-values.snapshot"

  mkdir -p "${mockbin}" "${workdir}" "${sbt_home}"
  install_common_mocks "${mockbin}"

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

  mkdir -p "${sbt_home}/boot"
  : >"${sbt_home}/boot/bootstrap.lock"

  (
    cd "${workdir}"
    PATH="${mockbin}:${PATH}" \
      TEST_LOG_FILE="${log_file}" \
      TEST_VALUES_SNAPSHOT="${values_snapshot}" \
      TEST_ARCHIVE_FILE="${archive_payload}" \
      SBT_HOME="${sbt_home}" \
      COURSIER_CACHE="${sbt_home}/coursier-cache" \
      GALAXIO_WARMUP_DIR="warmup-project" \
      GALAXIO_MINIMAL_WARMUP_DIR="warmup-minimal" \
      GALAXIO_WARMUP_VALUES_FILE="warmup-values.yaml" \
      GALAXIO_TEMPLATE_REGISTRY="${registry}" \
      GALAXIO_TEMPLATE_NAME="${template_name}" \
      GALAXIO_TEMPLATES_ARCHIVE_URL="${archive_url}" \
      GALAXIO_TEMPLATE_REGISTRY_DIR="warmup-registry" \
      GALAXIO_TEMPLATES_DIR="warmup-templates" \
      sh "${SCRIPT}" 1.11.3 3.13.5 1.10.4 4.18.1
  )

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
  assert_not_exists "${sbt_home}/boot/bootstrap.lock"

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
  log_file="${tmpdir}/commands.log"
  values_snapshot="${tmpdir}/warmup-values.snapshot"
  archive_root="${tmpdir}/archive-root"
  archive_payload="${tmpdir}/templates.tar.gz"

  mkdir -p "${mockbin}" "${workdir}" "${sbt_home}"
  install_common_mocks "${mockbin}"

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

  mkdir -p "${sbt_home}/boot"
  : >"${sbt_home}/boot/bootstrap.lock"

  mkdir -p "${workdir}/warmup-project"
  printf 'keep me\n' >"${workdir}/warmup-project/existing.txt"
  printf 'keep me\n' >"${workdir}/warmup-values.yaml"

  (
    cd "${workdir}"
    PATH="${mockbin}:${PATH}" \
      TEST_LOG_FILE="${log_file}" \
      TEST_VALUES_SNAPSHOT="${values_snapshot}" \
      TEST_ARCHIVE_FILE="${archive_payload}" \
      SBT_HOME="${sbt_home}" \
      COURSIER_CACHE="${sbt_home}/coursier-cache" \
      GALAXIO_WARMUP_DIR="warmup-project" \
      GALAXIO_MINIMAL_WARMUP_DIR="warmup-minimal" \
      GALAXIO_WARMUP_VALUES_FILE="warmup-values.yaml" \
      GALAXIO_TEMPLATE_NAME="custom/scala-sbt" \
      GALAXIO_TEMPLATES_ARCHIVE_URL="https://example.invalid/templates-gatling.tar.gz" \
      GALAXIO_TEMPLATE_REGISTRY_DIR="warmup-registry" \
      GALAXIO_TEMPLATES_DIR="warmup-templates" \
      sh "${SCRIPT}" 1.11.3 3.13.5 1.10.4 4.18.1
  )

  assert_exists "${values_snapshot}"
  assert_exists "${workdir}/warmup-project"
  assert_exists "${workdir}/warmup-project/existing.txt"
  assert_exists "${workdir}/warmup-values.yaml"
  assert_file_equals "${workdir}/warmup-values.yaml" "keep me"
  assert_not_exists "${workdir}/warmup-registry"
  assert_not_exists "${workdir}/warmup-templates"
  assert_file_contains "${log_file}" "galaxio|pwd=${workdir}|template init custom/scala-sbt --destination ./warmup-project --values ./warmup-values.yaml.tmp."
  assert_not_exists "${sbt_home}/boot/bootstrap.lock"

  rm -rf "${tmpdir}"
  trap - EXIT INT TERM
  printf 'PASS: existing paths are preserved and new paths are cleaned up\n'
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
  log_file="${tmpdir}/commands.log"
  values_snapshot="${tmpdir}/warmup-values.snapshot"
  archive_root="${tmpdir}/archive-root"
  archive_payload="${tmpdir}/templates.tar.gz"

  mkdir -p "${mockbin}" "${workdir}" "${sbt_home}"
  install_common_mocks "${mockbin}"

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
output_file=""
prev=""
for arg in "$@"; do
  if [ "${prev}" = "-o" ]; then
    output_file="${arg}"
  fi
  prev="${arg}"
done
cp "${TEST_ARCHIVE_FILE}" "${output_file}"
EOF
  chmod +x "${mockbin}/curl"

  (
    cd "${workdir}"
    PATH="${mockbin}:${PATH}" \
      TEST_LOG_FILE="${log_file}" \
      TEST_VALUES_SNAPSHOT="${values_snapshot}" \
      TEST_ARCHIVE_FILE="${archive_payload}" \
      SBT_HOME="${sbt_home}" \
      COURSIER_CACHE="${sbt_home}/coursier-cache" \
      GALAXIO_TEMPLATE_REGISTRY="" \
      GALAXIO_TEMPLATES_REF="" \
      GALAXIO_TEMPLATES_ARCHIVE_URL="" \
      sh "${SCRIPT}" 1.13.2 3.13.5 1.31.0 4.18.1
  )

  assert_file_contains "${log_file}" "https://github.com/galax-io/templates-gatling/archive/refs/tags/v0.16.10.tar.gz"
  if grep -F -- 'refs/heads/main' "${log_file}" >/dev/null 2>&1; then
    fail "expected pinned tag URL instead of refs/heads/main"
  fi

  rm -rf "${tmpdir}"
  trap - EXIT INT TERM
  printf 'PASS: default templates ref is pinned to tag v0.16.10\n'
}

run_case "local bootstrap defaults" "" "gatling/scala-sbt" "https://example.invalid/templates-gatling.tar.gz" "local:./warmup-registry"
run_case "custom registry and template" "local:/tmp/custom-registry" "custom/scala-sbt" "" "local:/tmp/custom-registry"
run_preserve_existing_paths_case
run_pinned_default_ref_case
run_spdx_header_case
