#!/usr/bin/env bash

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
SCRIPT="${REPO_ROOT}/.github/scripts/check-inputs.sh"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT INT TERM

make_clean_repo() {
  local dir="$1"
  mkdir -p "${dir}/.github/workflows" "${dir}/.github/actions/setup-buildkit" "${dir}/resources" "${dir}/tests"
  cp "${REPO_ROOT}"/*.Dockerfile "${dir}/"
  cp "${REPO_ROOT}/.github/versions.env" "${dir}/.github/versions.env"
  cp "${REPO_ROOT}/.github/workflows/"*.yml "${dir}/.github/workflows/"
  cp "${REPO_ROOT}/.github/actions/setup-buildkit/action.yml" "${dir}/.github/actions/setup-buildkit/"
  cp "${REPO_ROOT}/resources/sbt-warmup.sh" "${dir}/resources/sbt-warmup.sh"
  cp -R "${REPO_ROOT}/tests/fixtures" "${dir}/tests/fixtures"
}

assert_fails_with() {
  local dir="$1"
  local pattern="$2"
  local label="$3"
  local err="${tmpdir}/err"
  if bash "${SCRIPT}" "${dir}" >/dev/null 2>"${err}"; then
    fail "${label}: expected check-inputs.sh to fail"
  fi
  grep -qF -- "${pattern}" "${err}" || fail "${label}: expected '${pattern}' in stderr, got: $(cat "${err}")"
  printf 'PASS: %s\n' "${label}"
}

# 1. Real repository passes.
bash "${SCRIPT}" "${REPO_ROOT}" >/dev/null || fail "repository failed check-inputs.sh: $(bash "${SCRIPT}" "${REPO_ROOT}" 2>&1 || true)"
printf 'PASS: repository passes check-inputs.sh\n'

# 2. Rejects =latest default.
d="${tmpdir}/latest"
make_clean_repo "${d}"
sed 's/^ARG BASE_VERSION$/ARG BASE_VERSION=latest/' "${d}/gatling-builder.Dockerfile" >"${d}/tmp"
mv "${d}/tmp" "${d}/gatling-builder.Dockerfile"
assert_fails_with "${d}" "latest" "rejects =latest default"

# 3. Rejects unpinned FROM without digest.
d="${tmpdir}/unpinned-from"
make_clean_repo "${d}"
sed 's|^FROM debian:bookworm-slim@sha256:[0-9a-f]* AS downloader|FROM debian:bookworm-slim AS downloader|' "${d}/java.Dockerfile" >"${d}/tmp"
mv "${d}/tmp" "${d}/java.Dockerfile"
assert_fails_with "${d}" "not pinned by @sha256 digest" "rejects unpinned FROM"

# 4. Rejects unpinned GitHub Action.
d="${tmpdir}/unpinned-action"
make_clean_repo "${d}"
sed 's|actions/checkout@[0-9a-f]\{40\}|actions/checkout@v7|' "${d}/.github/workflows/build.yml" >"${d}/tmp"
mv "${d}/tmp" "${d}/.github/workflows/build.yml"
assert_fails_with "${d}" "40-char commit SHA" "rejects unpinned GitHub Action"

# 5. Rejects main fallback in sbt-warmup.sh.
d="${tmpdir}/warmup-main"
make_clean_repo "${d}"
sed 's|"v[0-9][0-9.]*"|"main"|' "${d}/resources/sbt-warmup.sh" >"${d}/tmp"
mv "${d}/tmp" "${d}/resources/sbt-warmup.sh"
assert_fails_with "${d}" "must not fall back to 'main'" "rejects main fallback in sbt-warmup.sh"

# 6. Rejects version drift between versions.env and Dockerfile ARG.
d="${tmpdir}/drift"
make_clean_repo "${d}"
sed 's/^MAVEN_VERSION=.*/MAVEN_VERSION=3.9.99/' "${d}/.github/versions.env" >"${d}/tmp"
mv "${d}/tmp" "${d}/.github/versions.env"
assert_fails_with "${d}" "does not match .github/versions.env" "rejects version drift"

d="${tmpdir}/drift-arm64"
make_clean_repo "${d}"
sed 's/^GALAXIO_CLI_CHECKSUM_ARM64=.*/GALAXIO_CLI_CHECKSUM_ARM64=0/' "${d}/.github/versions.env" >"${d}/tmp"
mv "${d}/tmp" "${d}/.github/versions.env"
assert_fails_with "${d}" "GALAXIO_CLI_CHECKSUM_ARM64=" "rejects arm64 checksum drift"

# 7. Rejects missing explicit GALAXIO_CLI_CHECKSUM in _build-images.yml.
d="${tmpdir}/missing-arg"
make_clean_repo "${d}"
grep -v 'GALAXIO_CLI_CHECKSUM=' "${d}/.github/workflows/_build-images.yml" >"${d}/tmp"
mv "${d}/tmp" "${d}/.github/workflows/_build-images.yml"
assert_fails_with "${d}" "GALAXIO_CLI_CHECKSUM" "rejects missing explicit GALAXIO_CLI_CHECKSUM"

# 8. Rejects fixture sbt.version drift from versions.env.
d="${tmpdir}/fixture-sbt-drift"
make_clean_repo "${d}"
printf 'sbt.version=0.0.0\n' >"${d}/tests/fixtures/sbt/project/build.properties"
assert_fails_with "${d}" "tests/fixtures/sbt/project/build.properties" "rejects fixture sbt.version drift"

# 9. Rejects fixture Maven gatling.version drift from versions.env.
d="${tmpdir}/fixture-maven-drift"
make_clean_repo "${d}"
sed 's|<gatling.version>.*</gatling.version>|<gatling.version>0.0.0</gatling.version>|' \
  "${d}/tests/fixtures/maven/pom.xml" >"${d}/tmp"
mv "${d}/tmp" "${d}/tests/fixtures/maven/pom.xml"
assert_fails_with "${d}" "tests/fixtures/maven/pom.xml" "rejects fixture maven gatling.version drift"

# 10. Rejects non-numeric --chown with COPY --link.
d="${tmpdir}/non-numeric-chown"
make_clean_repo "${d}"
sed 's|--chown=65532:65532|--chown=nonroot:nonroot|' \
  "${d}/gatling-builder.Dockerfile" >"${d}/tmp"
mv "${d}/tmp" "${d}/gatling-builder.Dockerfile"
assert_fails_with "${d}" "--chown=nonroot:nonroot" "rejects non-numeric COPY --link --chown"

# 11. Rejects 0:0 --chown with COPY --link.
d="${tmpdir}/root-chown"
make_clean_repo "${d}"
sed 's|--chown=65532:65532|--chown=0:0|' \
  "${d}/gatling-builder.Dockerfile" >"${d}/tmp"
mv "${d}/tmp" "${d}/gatling-builder.Dockerfile"
assert_fails_with "${d}" "--chown=0:0" "rejects 0:0 COPY --link --chown"

# 12. Rejects missing explicit BUILDER_TOOL in _build-images.yml.
d="${tmpdir}/missing-builder-tool"
make_clean_repo "${d}"
grep -v 'echo "BUILDER_TOOL=' "${d}/.github/workflows/_build-images.yml" >"${d}/tmp"
mv "${d}/tmp" "${d}/.github/workflows/_build-images.yml"
assert_fails_with "${d}" "BUILDER_TOOL" "rejects missing explicit BUILDER_TOOL"

# 13. SPDX header check.
[[ "$(sed -n 1p "${SCRIPT}")" == '#!/usr/bin/env bash' ]] || fail "shebang must be on line 1"
[[ "$(sed -n 2p "${SCRIPT}")" == '# SPDX-License-Identifier: Apache-2.0' ]] || fail "SPDX header must be on line 2"
[[ -x "${SCRIPT}" ]] || fail "check-inputs.sh must be executable"
printf 'PASS: check-inputs.sh carries SPDX header and is executable\n'
