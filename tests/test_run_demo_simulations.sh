#!/usr/bin/env bash

# Hermetic tests of tests/run_demo_simulations.sh and of its use in the build workflow. The stub canary of the demo
# checkout answers as told by the case and records the compose files it was given.

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
IMAGE=galaxioteam/gatling-sbt-runtime:17-local

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

demo() {
  rm -rf "${WORK}/demo"
  mkdir -p "${WORK}/demo/scripts"
  touch "${WORK}/demo/docker-compose.yml"
  cat >"${WORK}/demo/scripts/canary.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>calls
printf '%s\n' "${COMPOSE_FILE:-}" >compose-files
case "$1" in
  run) exit "${CANARY_RUN:-0}" ;;
  verdict) exit "${CANARY_VERDICT:-0}" ;;
esac
EOF
}

demo
bash "${REPO_ROOT}/tests/run_demo_simulations.sh" "${IMAGE}" "${WORK}/demo" || fail "a good run is not accepted"
[[ "$(cat "${WORK}/demo/calls")" == $'run http\nverdict http' ]] || fail "expected the run and its verdict, got: $(cat "${WORK}/demo/calls")"
printf 'PASS: the simulations run and their verdict is asked for\n'

override="$(sed 's/^docker-compose\.yml://' "${WORK}/demo/compose-files")"
[[ "${override}" != "$(cat "${WORK}/demo/compose-files")" ]] || fail "the compose file of demo is not used first"
grep -qxF "    image: ${IMAGE}" "${WORK}/demo/${override}" || fail "the runner does not take the image under test"
grep -qxF '    pull_policy: never' "${WORK}/demo/${override}" || fail "an image that is not here could be pulled"
printf 'PASS: the runner takes the image under test and never a pulled one\n'

demo
if CANARY_VERDICT=1 bash "${REPO_ROOT}/tests/run_demo_simulations.sh" "${IMAGE}" "${WORK}/demo"; then fail "a red verdict is accepted"; fi
demo
if CANARY_RUN=1 bash "${REPO_ROOT}/tests/run_demo_simulations.sh" "${IMAGE}" "${WORK}/demo"; then fail "a failed run is accepted"; fi
printf 'PASS: a failed run and a red verdict fail\n'

if bash "${REPO_ROOT}/tests/run_demo_simulations.sh" "${IMAGE}" 2>/dev/null; then fail "a missing argument is accepted"; fi
printf 'PASS: a missing argument is refused\n'

grep -qF 'tests/run_demo_simulations.sh "${IMAGE}" demo' "${REPO_ROOT}/.github/workflows/_build-images.yml" ||
  fail "_build-images.yml does not run the simulations of demo"
printf 'PASS: the build runs them\n'
