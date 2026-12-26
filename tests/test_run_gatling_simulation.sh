#!/usr/bin/env bash

# Hermetic tests of tests/run_gatling_simulation.sh and of its use in the build workflows. The stub docker runs the
# command as the runtime images do, through ENTRYPOINT ["/bin/bash", "-c"].

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

mkdir -p "${WORK}/bin" "${WORK}/repo/tests"
cp "${REPO_ROOT}/tests/run_gatling_simulation.sh" "${WORK}/repo/tests/"
for tool in sbt maven gradle; do
  # A simulation.log of an earlier local run must not count as this run's.
  mkdir -p "${WORK}/repo/tests/fixtures/${tool}/target/gatling/old"
  touch "${WORK}/repo/tests/fixtures/${tool}/target/gatling/old/simulation.log"
done

cat >"${WORK}/bin/docker" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1" == run ]] || exit 0
shift
network_none=false
while [[ "$1" == -* ]]; do
  case "$1" in
    --network=none)
      network_none=true
      shift
      ;;
    --network)
      [[ "${2:-}" == none ]] || {
        echo "expected --network none" >&2
        exit 91
      }
      network_none=true
      shift 2
      ;;
    -v)
      host="${2%%:*}"
      mount="${2#*:}"
      [[ "${mount}" == *:ro ]] || {
        echo "the fixture is mounted writable" >&2
        exit 90
      }
      mount="${mount%:ro}"
      shift 2
      ;;
    *) shift ;;
  esac
done
[[ "${network_none}" == true ]] || {
  echo "missing --network=none" >&2
  exit 91
}
printf '%s\n' "$1" >"${STUB_DIR}/image"
shift
exec /bin/bash -c "${@//"${mount}"/"${host}"}"
EOF

cat >"${WORK}/bin/build-tool" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s %s\n' "$(basename "$0")" "$*" >"${STUB_DIR}/command"
if [[ "${STUB_MODE}" != nothing ]]; then
  mkdir -p target/gatling/new
  touch target/gatling/new/simulation.log
fi
[[ "${STUB_MODE}" != failure ]]
EOF
chmod +x "${WORK}/bin/docker" "${WORK}/bin/build-tool"
for tool in sbt mvn gradle; do ln -s build-tool "${WORK}/bin/${tool}"; done

simulation() {
  rm -f "${WORK}/command" "${WORK}/image"
  STUB_DIR="${WORK}" STUB_MODE="$1" PATH="${WORK}/bin:${PATH}" \
    bash "${WORK}/repo/tests/run_gatling_simulation.sh" "${@:2}" >"${WORK}/output" 2>&1 </dev/null
}

for case in 'sbt|sbt Gatling / testOnly computerdatabase.BasicSimulation' \
  'maven|mvn -o -q gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation' \
  'gradle|gradle --offline --no-daemon gatlingRun -Dgatling.simulationClass=computerdatabase.BasicSimulation'; do
  tool="${case%%|*}"
  simulation success an/image:tag "${tool}" || fail "${tool}: a simulation that ran is a failure: $(cat "${WORK}/output")"
  [[ "$(cat "${WORK}/command")" == "${case#*|}" ]] || fail "${tool}: ran '$(cat "${WORK}/command")'"
  [[ "$(cat "${WORK}/image")" == an/image:tag ]] || fail "${tool}: ran the image '$(cat "${WORK}/image")'"
  if simulation failure an/image:tag "${tool}"; then fail "${tool}: a failed build tool is a success"; fi
  if simulation nothing an/image:tag "${tool}"; then fail "${tool}: a run without a simulation is a success"; fi
  grep -qF 'no simulation ran' "${WORK}/output" || fail "${tool}: does not say that no simulation ran"
  printf 'PASS: %s runs BasicSimulation and fails when it fails or does not run\n' "${tool}"
done

if simulation success an/image:tag ant; then fail 'an unknown build tool is a success'; fi
if simulation success; then fail 'a missing image is a success'; fi
printf 'PASS: wrong arguments fail\n'

step="$(awk '/^      - name: Run Gatling BasicSimulation smoke test$/ { found = 1; next }
  found && /^(      - |  [^ ])/ { exit } found' "${REPO_ROOT}/.github/workflows/_build-images.yml")"
# shellcheck disable=SC2016
grep -qxF '        run: tests/run_gatling_simulation.sh "${IMAGE}" "${TOOL}"' <<<"${step}" ||
  fail "_build-images.yml: the smoke test does not run tests/run_gatling_simulation.sh"
printf 'PASS: _build-images.yml runs the simulation through the script\n'

for workflow in build.yml pull-request-build.yml; do
  grep -qF 'uses: ./.github/workflows/_build-images.yml' "${REPO_ROOT}/.github/workflows/${workflow}" ||
    fail "${workflow}: does not call _build-images.yml"
  printf 'PASS: %s calls _build-images.yml\n' "${workflow}"
done
