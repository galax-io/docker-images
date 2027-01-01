#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# /usr/local/bin/sbt of the sbt images. Runs the sbt launcher script as it is, except where the warmed cache cannot be
# written and HOME can, as in a sandbox that leaves /opt read-only, closes /home and drops the image's variables: there
# the cache is copied into HOME once and sbt is pointed at the copy, with /dev/urandom as its seed source, since such a
# sandbox may close /dev/random.

set -euo pipefail

launcher="${SBT_WRAPPER_LAUNCHER:-/usr/local/libexec/sbt}"
shared="${SBT_WRAPPER_CACHE:-/opt/sbt-cache}"

writable() {
  local probe
  probe="$(mktemp "$1/.write-probe.XXXXXX" 2>/dev/null)" && rm -f "${probe}"
}

needs_copy() {
  local cache="${COURSIER_CACHE:-${shared}/.cache/coursier/v1}"
  [[ -d "${shared}/.sbt" && -d "${cache}" ]] && ! writable "${cache}" &&
    [[ -n "${HOME:-}" ]] && writable "${HOME}" && [[ ! "${HOME}/.sbt" -ef "${shared}/.sbt" ]]
}

strip_cache_opts() {
  local -a tokens=() kept=()
  local tok
  IFS=$' \t\r\n' read -r -d '' -a tokens < <(printf '%s' "$1") || true
  for tok in "${tokens[@]}"; do
    case "${tok}" in
      -Dsbt.boot.directory=/home/nonroot | -Dsbt.boot.directory=/home/nonroot/* | \
        -Dsbt.global.base=/home/nonroot | -Dsbt.global.base=/home/nonroot/* | \
        -Dcoursier.cache=/home/nonroot | -Dcoursier.cache=/home/nonroot/*) ;;
      *) kept+=("${tok}") ;;
    esac
  done
  if ((${#kept[@]} > 0)); then
    printf '%s' "${kept[*]}"
  fi
}

if ! needs_copy; then
  exec "${launcher}" "$@"
fi

if [[ ! -e "${HOME}/.sbt/.seeded" ]]; then
  mkdir -p "${HOME}/.sbt" "${HOME}/.cache"
  for part in .sbt .cache; do
    cp -Rfp "${shared}/${part}/." "${HOME}/${part}/"
    chmod -R u+w "${HOME}/${part}"
  done
  : >"${HOME}/.sbt/.seeded"
fi

export COURSIER_CACHE="${HOME}/.cache/coursier/v1"
export SBT_HOME="${HOME}/.sbt"
export JAVA_HOME="${JAVA_HOME:-/opt/java/openjdk}"
if [[ -n "${SBT_OPTS:-}" ]]; then
  SBT_OPTS="$(strip_cache_opts "${SBT_OPTS}")"
  export SBT_OPTS
fi

exec "${launcher}" \
  -Dconfig.override_with_env_vars=true \
  -Dfile.encoding=UTF-8 \
  -Dsbt.ci=true \
  -Dsbt.rootdir=true \
  -Djava.security.egd=file:/dev/urandom \
  "-Duser.home=${HOME}" \
  "-Dsbt.boot.directory=${HOME}/.sbt/boot" \
  "-Dsbt.global.base=${HOME}/.sbt" \
  "-Dsbt.ivy.home=${HOME}/.ivy2" \
  "-Dcoursier.cache=${COURSIER_CACHE}" \
  "$@"
