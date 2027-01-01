#!/usr/bin/env bash
# Runs BasicSimulation of tests/fixtures/<tool> offline (--network=none) in a gatling runtime image
# against its warmed cache.
# Usage: tests/run_gatling_simulation.sh <image> <sbt|maven|gradle>
# Fails when the build tool fails, no simulation ran, or its assertion did not hold.

set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "Usage: $0 <image> <sbt|maven|gradle>" >&2
  exit 1
fi
IMAGE="$1"
TOOL="$2"

case "${TOOL}" in
  sbt) run='sbt "Gatling / testOnly computerdatabase.BasicSimulation"' ;;
  maven) run='mvn -o -q gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation' ;;
  gradle) run='gradle --offline --no-daemon gatlingRun -Dgatling.simulationClass=computerdatabase.BasicSimulation' ;;
  *)
    echo "unknown build tool: ${TOOL}" >&2
    exit 1
    ;;
esac

# The checkout belongs to another user than the image's 65532, so the build runs in a copy. The image's ENTRYPOINT is
# `/usr/local/bin/runtime-entrypoint.sh`: a single argument runs as a shell command string.
fixture="$(CDPATH='' cd "$(dirname "$0")" && pwd)/fixtures/${TOOL}"
docker run --rm --network=none -v "${fixture}:/fixture:ro" "${IMAGE}" "
  set -euo pipefail
  cd \"\$(mktemp -d)\"
  cp -R /fixture/. .
  rm -rf target build
  ${run}
  [[ -n \"\$(find . -name simulation.log)\" ]] || { echo 'no simulation ran' >&2; exit 1; }
"
