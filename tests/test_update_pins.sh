#!/usr/bin/env bash

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
SCRIPT="${REPO_ROOT}/.github/scripts/update-pins.sh"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT INT TERM

sum_of() {
  printf "%064d" 0 | tr 0 "$1"
}

mkdir -p "${tmpdir}/bin"
cat >"${tmpdir}/bin/curl" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${@: -1}" >"${CURL_URL}"
cat "${CURL_BODY}"
EOF
chmod +x "${tmpdir}/bin/curl"
export CURL_BODY="${tmpdir}/checksums.txt" CURL_URL="${tmpdir}/url" PATH="${tmpdir}/bin:${PATH}"

make_repo() {
  mkdir -p "$1/.github"
  cp -R "${REPO_ROOT}"/*.Dockerfile "${REPO_ROOT}/README.md" "${REPO_ROOT}/docs" "$1/"
  sed 's/^GALAXIO_CLI_VERSION=.*/GALAXIO_CLI_VERSION=99.1.2/' "${REPO_ROOT}/.github/versions.env" >"$1/.github/versions.env"
}

pin() {
  sed -n "s/^$1=//p" "${REPO_ROOT}/.github/versions.env"
}

printf '%s  galaxio_99.1.2_linux_amd64.tar.gz\n%s  galaxio_99.1.2_linux_arm64.tar.gz\n%s  galaxio_99.1.2_darwin_arm64.tar.gz\n' \
  "$(sum_of a)" "$(sum_of b)" "$(sum_of c)" >"${CURL_BODY}"
d="${tmpdir}/new"
make_repo "${d}"
bash "${SCRIPT}" "${d}" || fail "a new version: the script failed"
grep -qxF "https://github.com/galax-io/galaxio-cli/releases/download/v99.1.2/checksums.txt" "${CURL_URL}" ||
  fail "the checksums come from another place: $(cat "${CURL_URL}")"
for file in .github/versions.env java.Dockerfile gatling-builder.Dockerfile; do
  grep -qE "^(ARG )?GALAXIO_CLI_VERSION=99\.1\.2$" "${d}/${file}" || fail "${file}: the version is not new"
  grep -qE "^(ARG )?GALAXIO_CLI_CHECKSUM=$(sum_of a)$" "${d}/${file}" || fail "${file}: the amd64 checksum is not new"
  grep -qE "^(ARG )?GALAXIO_CLI_CHECKSUM_ARM64=$(sum_of b)$" "${d}/${file}" || fail "${file}: the arm64 checksum is not new"
done
for old in "$(pin GALAXIO_CLI_CHECKSUM)" "$(pin GALAXIO_CLI_CHECKSUM_ARM64)" \
  "GALAXIO_CLI_VERSION=$(pin GALAXIO_CLI_VERSION)" "\`galaxio\` \`$(pin GALAXIO_CLI_VERSION)\`" "\`galaxio\` (\`$(pin GALAXIO_CLI_VERSION)\`"; do
  if grep -rqF -- "${old}" "${d}"; then fail "left behind: ${old}"; fi
done
printf 'PASS: a new version reaches every place with its checksums\n'

for page in README.md $(cd "${REPO_ROOT}" && find docs -name '*.md'); do
  [ "$(wc -l <"${d}/${page}")" = "$(wc -l <"${REPO_ROOT}/${page}")" ] || fail "${page} lost lines"
done
[ "$(diff "${REPO_ROOT}/.github/versions.env" "${d}/.github/versions.env" | grep -c '^>')" = 3 ] ||
  fail "versions.env: something else changed"
printf 'PASS: nothing else changes\n'

printf '%s  galaxio_99.1.2_linux_amd64.tar.gz\n' "$(sum_of a)" >"${CURL_BODY}"
d="${tmpdir}/missing"
make_repo "${d}"
cp -R "${d}" "${d}.before"
if bash "${SCRIPT}" "${d}" 2>"${tmpdir}/err"; then fail "a release without arm64: expected a failure"; fi
grep -qF 'has no checksum for linux_arm64' "${tmpdir}/err" || fail "a release without arm64: $(cat "${tmpdir}/err")"
diff -r "${d}.before" "${d}" >/dev/null || fail "a release without arm64: files changed"
printf 'PASS: a release without a checksum changes nothing\n'
