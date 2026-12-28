#!/usr/bin/env bash
# Runs the HTTP simulations of galax-io/demo-repository in a gatling sbt runtime image, before its release: the library,
# the plugins and the galaxio of the image work together. MixedLoad, one of them, uses every plugin.
# Usage: tests/run_demo_simulations.sh <image> <checkout of demo-repository>
# Fails when a simulation did not run, a request failed, or galaxio could not read a run.

set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "Usage: $0 <image> <checkout of demo-repository>" >&2
  exit 1
fi
IMAGE="$1"

cd "$2"
cat >docker-compose.image.yml <<YAML
services:
  runner:
    image: ${IMAGE}
    pull_policy: never
YAML
chmod -R a+rwX .
export COMPOSE_FILE=docker-compose.yml:docker-compose.image.yml
bash scripts/canary.sh run http
bash scripts/canary.sh verdict http
