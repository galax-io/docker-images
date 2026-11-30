#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

# Builds galaxio-agent-runner on this machine, for its own platform, and pushes nothing.
# Usage: scripts/build-agent-runner.sh [TAG]   (default: galaxioteam/galaxio-agent-runner:local)
# Exit: 0 the image is built and loaded into the local container engine, 1 the build failed, 2 wrong arguments.

if [[ "$#" -gt 1 ]]; then
  echo "usage: ${0##*/} [TAG]" >&2
  exit 2
fi

repo_root="$(CDPATH='' cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tag="${1:-galaxioteam/galaxio-agent-runner:local}"

docker build --load --file "${repo_root}/galaxio-agent-runner.Dockerfile" --tag "${tag}" "${repo_root}"
printf 'Built %s\n' "${tag}"
