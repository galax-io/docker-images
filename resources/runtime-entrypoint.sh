#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Signal-forwarding entrypoint for gatling-runtime images.
# Preserves both the single-string shell contract ('cd /project && sbt ...') and direct multi-arg execution.

set -euo pipefail

if [[ $# -eq 0 ]]; then
  echo "Usage: runtime-entrypoint.sh <shell-command | command [args...]>" >&2
  exit 2
fi

if [[ -t 0 ]]; then
  if [[ $# -eq 1 ]]; then
    exec /bin/bash -c "$1"
  fi
  exec "$@"
fi

child=""
received_sig=""

# shellcheck disable=SC2329
forward() {
  local sig="$1"
  if [[ -z "${received_sig}" ]]; then
    received_sig="${sig}"
  fi
  if [[ -n "${child}" ]]; then
    kill "-${sig}" -- "-${child}" 2>/dev/null || kill "-${sig}" "${child}" 2>/dev/null || true
  fi
}

trap 'forward TERM' TERM
trap 'forward INT' INT

set +e
set -m
if [[ $# -eq 1 ]]; then
  # shellcheck disable=SC2016
  /bin/bash -c 'trap "exit 143" TERM; trap "exit 130" INT; cmd=$1; shift; eval "$cmd"' bash "$1" &
else
  "$@" &
fi
child=$!
set +m

status=0
while true; do
  wait "${child}"
  status=$?
  if ! kill -0 "${child}" 2>/dev/null; then
    break
  fi
done

if [[ -n "${received_sig}" ]]; then
  while kill -0 -- "-${child}" 2>/dev/null; do
    sleep 0.05
  done
  if [[ "${status}" -eq 0 ]]; then
    case "${received_sig}" in
      TERM) status=143 ;;
      INT) status=130 ;;
    esac
  fi
fi

exit "${status}"
