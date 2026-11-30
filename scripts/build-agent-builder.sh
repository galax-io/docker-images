#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

# Builds galaxio-agent-builder on this machine, on a runner this machine's container engine has, for its own platform,
# and pushes nothing. Build the runner first (scripts/build-agent-runner.sh).
# Usage: scripts/build-agent-builder.sh [TAG [RUNNER]]
#   TAG     default: galaxioteam/galaxio-agent-builder:local
#   RUNNER  default: galaxioteam/galaxio-agent-runner:local
# Exit: 0 the image is built and loaded into the local container engine, 1 the build failed, 2 wrong arguments.

if [[ "$#" -gt 2 ]]; then
  echo "usage: ${0##*/} [TAG [RUNNER]]" >&2
  exit 2
fi

repo_root="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tag="${1:-galaxioteam/galaxio-agent-builder:local}"
runner="${2:-galaxioteam/galaxio-agent-runner:local}"

docker build --load --file "${repo_root}/galaxio-agent-builder.Dockerfile" \
  --build-arg "RUNNER_IMAGE=${runner}" --tag "${tag}" "${repo_root}"
printf 'Built %s\n' "${tag}"
