#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Hermetic suite of resources/sbt-wrapper.sh with a stub launcher.

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
SCRIPT="${REPO_ROOT}/resources/sbt-wrapper.sh"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

tmpdir="$(mktemp -d)"
trap 'chmod -R u+w "$tmpdir"; rm -rf "$tmpdir"' EXIT INT TERM

launcher="${tmpdir}/launcher"
cat >"${launcher}" <<'STUB'
#!/usr/bin/env bash
printf 'arg:%s\n' "$@"
printf 'COURSIER_CACHE=%s\n' "${COURSIER_CACHE:-}"
printf 'SBT_OPTS=%s\n' "${SBT_OPTS:-}"
STUB
chmod +x "${launcher}"

new_cache() {
  local dir="${tmpdir}/$1"
  mkdir -p "${dir}/.sbt/boot" "${dir}/.cache/coursier/v1"
  echo jar >"${dir}/.sbt/boot/launcher.jar"
  echo pom >"${dir}/.cache/coursier/v1/artifact.pom"
  printf '%s' "${dir}"
}

run() { # cache, home, then VAR=value pairs
  local cache="$1" home="$2"
  shift 2
  env -i PATH="${PATH}" HOME="${home}" SBT_WRAPPER_LAUNCHER="${launcher}" SBT_WRAPPER_CACHE="${cache}" "$@" \
    bash "${SCRIPT}" compile 'testOnly a.B'
}

passthrough=$'arg:compile\narg:testOnly a.B\nCOURSIER_CACHE=\nSBT_OPTS='

cache="$(new_cache writable)"
home="${tmpdir}/home-writable"
mkdir -p "${home}"
[[ "$(run "${cache}" "${home}")" == "${passthrough}" ]] || fail "a writable cache must leave the call as it is"
[[ ! -e "${home}/.sbt" ]] || fail "a writable cache must not be copied"
printf 'PASS: a writable cache is used where it is\n'

cache="$(new_cache readonly)"
chmod -R a-w "${cache}"
home="${tmpdir}/home with space"
mkdir -p "${home}"
out="$(run "${cache}" "${home}")"
[[ -w "${home}/.cache/coursier/v1/artifact.pom" && -f "${home}/.sbt/boot/launcher.jar" ]] || fail "a read-only cache must be copied into HOME, writable"
for line in "arg:-Djava.security.egd=file:/dev/urandom" "arg:-Duser.home=${home}" "arg:-Dsbt.boot.directory=${home}/.sbt/boot" "arg:-Dsbt.global.base=${home}/.sbt" \
  "arg:-Dcoursier.cache=${home}/.cache/coursier/v1" "COURSIER_CACHE=${home}/.cache/coursier/v1"; do
  grep -qxF -- "${line}" <<<"${out}" || fail "expected '${line}' for a read-only cache, got: ${out}"
done
[[ "$(grep -xF -A1 'arg:compile' <<<"${out}" | tail -1)" == 'arg:testOnly a.B' ]] || fail "the arguments of the call must stay whole and last"
printf 'PASS: a read-only cache is copied into HOME and sbt is pointed at the copy\n'

echo changed >"${home}/.sbt/boot/launcher.jar"
run "${cache}" "${home}" >/dev/null
[[ "$(cat "${home}/.sbt/boot/launcher.jar")" == changed ]] || fail "a seeded HOME must not be copied over again"
printf 'PASS: a seeded HOME is copied once\n'

own="${tmpdir}/own-coursier"
mkdir -p "${own}" "${tmpdir}/home-own"
[[ "$(run "${cache}" "${tmpdir}/home-own" COURSIER_CACHE="${own}")" == $'arg:compile\narg:testOnly a.B\nCOURSIER_CACHE='"${own}"$'\nSBT_OPTS=' ]] || fail "a writable COURSIER_CACHE of the caller must win"
printf 'PASS: a writable COURSIER_CACHE of the caller is left alone\n'

mkdir -p "${tmpdir}/home-readonly"
chmod a-w "${tmpdir}/home-readonly"
[[ "$(run "${cache}" "${tmpdir}/home-readonly")" == "${passthrough}" ]] || fail "a read-only HOME must leave the call as it is"
printf 'PASS: with a read-only HOME the call is left as it is\n'

mkdir -p "${tmpdir}/home-linked"
ln -s "${cache}/.sbt" "${tmpdir}/home-linked/.sbt"
[[ "$(run "${cache}" "${tmpdir}/home-linked")" == "${passthrough}" ]] || fail "the image's own HOME must not be copied onto itself"
printf 'PASS: a HOME that links to the cache is not copied onto itself\n'

sample_opts="-Dconfig.override_with_env_vars=true -Dsbt.boot.directory=/home/nonroot/.sbt/boot -Dsbt.global.base=/home/nonroot/.sbt -Dsbt.ivy.home=/home/nonroot/.ivy2 -Dcoursier.cache=/home/nonroot/.cache/coursier/v1 -Duser.home=/home/nonroot -Xmx2g"
home_opts="${tmpdir}/home-opts"
mkdir -p "${home_opts}"
out_opts="$(run "${cache}" "${home_opts}" SBT_OPTS="${sample_opts}")"
grep -qxF -- 'SBT_OPTS=-Dconfig.override_with_env_vars=true -Dsbt.ivy.home=/home/nonroot/.ivy2 -Duser.home=/home/nonroot -Xmx2g' <<<"${out_opts}" ||
  fail "expected only /home/nonroot image cache flags stripped from SBT_OPTS in read-only mode, got: ${out_opts}"
printf 'PASS: only image /home/nonroot cache flags are stripped from SBT_OPTS for a read-only cache\n'

custom_opts="-Dsbt.global.base=/cache/sbt -Dsbt.ivy.home=/cache/ivy -Duser.home=/cache/home -Dcoursier.cache=/home/nonroot/.cache/coursier/v1 -Xmx2g"
home_custom="${tmpdir}/home-custom"
mkdir -p "${home_custom}"
out_custom="$(run "${cache}" "${home_custom}" SBT_OPTS="${custom_opts}")"
grep -qxF -- 'SBT_OPTS=-Dsbt.global.base=/cache/sbt -Dsbt.ivy.home=/cache/ivy -Duser.home=/cache/home -Xmx2g' <<<"${out_custom}" ||
  fail "expected user custom cache paths preserved in SBT_OPTS, got: ${out_custom}"
printf 'PASS: user custom cache paths in SBT_OPTS are preserved for a read-only cache\n'

multiline_opts=$'-Dconfig.override_with_env_vars=true   -Dsbt.boot.directory=/home/nonroot/.sbt/boot\n  -Dsbt.global.base=/home/nonroot/.sbt\t-Dcoursier.cache=/home/nonroot/.cache/coursier/v1\n  -Xmx2g -XX:+UseG1GC'
home_multi="${tmpdir}/home-multi"
mkdir -p "${home_multi}"
out_multi="$(run "${cache}" "${home_multi}" SBT_OPTS="${multiline_opts}")"
grep -qxF -- 'SBT_OPTS=-Dconfig.override_with_env_vars=true -Xmx2g -XX:+UseG1GC' <<<"${out_multi}" ||
  fail "expected multi-line SBT_OPTS stripped cleanly, got: ${out_multi}"
printf 'PASS: multi-line and multi-space SBT_OPTS are stripped cleanly\n'

only_cache_opts="-Dsbt.boot.directory=/home/nonroot/.sbt/boot -Dsbt.global.base=/home/nonroot/.sbt -Dcoursier.cache=/home/nonroot/.cache/coursier/v1"
home_empty="${tmpdir}/home-empty"
mkdir -p "${home_empty}"
out_empty="$(run "${cache}" "${home_empty}" SBT_OPTS="${only_cache_opts}")"
grep -qxF -- 'SBT_OPTS=' <<<"${out_empty}" ||
  fail "expected SBT_OPTS empty when only image cache flags were set, got: ${out_empty}"
printf 'PASS: SBT_OPTS becomes empty cleanly when only image cache flags are set\n'

writable_cache="$(new_cache writable-opts)"
home_wopts="${tmpdir}/home-wopts"
mkdir -p "${home_wopts}"
out_wopts="$(run "${writable_cache}" "${home_wopts}" SBT_OPTS="${sample_opts}")"
grep -qxF -- "SBT_OPTS=${sample_opts}" <<<"${out_wopts}" ||
  fail "expected SBT_OPTS untouched for a writable cache, got: ${out_wopts}"
printf 'PASS: SBT_OPTS is untouched for a writable cache\n'
