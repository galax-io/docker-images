#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Signal-forwarding entrypoint for gatling-runtime images.
# Preserves both the single-string shell contract ('cd /project && sbt ...') and direct multi-arg execution.

set -euo pipefail

if [[ $# -eq 0 ]]; then
  exit 0
fi

use_setsid=false
if command -v setsid >/dev/null 2>&1; then
  use_setsid=true
fi

child=""

# shellcheck disable=SC2329
forward() {
  local sig="$1"
  if [[ -n "${child}" ]]; then
    kill "-${sig}" -- "-${child}" 2>/dev/null || kill "-${sig}" "${child}" 2>/dev/null || true
  fi
}

trap 'forward TERM' TERM
trap 'forward INT' INT

set +e
if [[ "${use_setsid}" == "true" ]]; then
  if [[ $# -eq 1 ]]; then
    # shellcheck disable=SC2016
    setsid /bin/bash -c 'trap : TERM INT; eval "$1"' _ "$1" &
  else
    setsid "$@" &
  fi
else
  set -m
  if [[ $# -eq 1 ]]; then
    # shellcheck disable=SC2016
    /bin/bash -c 'trap : TERM INT; eval "$1"' _ "$1" &
  else
    "$@" &
  fi
  set +m
fi
child=$!

status=0
while true; do
  wait "${child}"
  status=$?
  if ! kill -0 "${child}" 2>/dev/null; then
    break
  fi
done
exit "${status}"
