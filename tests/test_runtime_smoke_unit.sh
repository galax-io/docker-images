#!/usr/bin/env bash

# Hermetic unit tests for tests/test_runtime_smoke.sh (including JAVA_VERSION assertion).

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
SCRIPT="${REPO_ROOT}/tests/test_runtime_smoke.sh"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT INT TERM

mockbin="${tmpdir}/mockbin"
mkdir -p "${mockbin}"

cat >"${mockbin}/docker" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case "${1:-}" in
  image) exit 0 ;;
  pull) exit 0 ;;
  run)
    shift
    while [[ "${1:-}" == -* ]]; do
      case "$1" in
        --tmpfs | --env | --network | -v) shift 2 ;;
        *) shift ;;
      esac
    done
    shift
    cmd="${1:-}"
    case "${cmd}" in
      *SigTermProbe.java*) echo "cid-sigterm" ;;
      "cat")
        if [[ "${MOCK_STDIN_OK:-1}" == "1" ]]; then
          cat
        else
          exit 0
        fi
        ;;
      "id -u") echo "65532" ;;
      "sbt --version") [[ "${MOCK_TOOL:-sbt}" == "sbt" ]] && echo "sbt 1.13.2" || exit 1 ;;
      "mvn --version") [[ "${MOCK_TOOL:-sbt}" == "maven" ]] && echo "Apache Maven 3.9.16" || exit 1 ;;
      "gradle --version") [[ "${MOCK_TOOL:-sbt}" == "gradle" ]] && echo "Gradle 8.14.9" || exit 1 ;;
      "exit 0") exit 0 ;;
      "stat -c '%a' /home/nonroot") echo "${MOCK_HOME_MODE:-1777}" ;;
      "cp -R /fixture /tmp/project && cd /tmp/project && sbt 'Gatling / compile' && test -f /tmp/.sbt/.seeded") exit "${MOCK_SEED_STATUS:-0}" ;;
      "java --version") printf 'openjdk %s 2026-10-20\nOpenJDK Runtime Environment\n' "${MOCK_JAVA_VER:-21.0.9}" ;;
      "stat -L -c '%u:%g' /home/nonroot/.sbt /home/nonroot/.cache")
        printf '%s\n%s\n' "${MOCK_CACHE_OWNER:-65532:65532}" "${MOCK_CACHE_OWNER:-65532:65532}"
        ;;
      "stat -L -c '%u:%g' /home/nonroot/.m2")
        printf '%s\n' "${MOCK_CACHE_OWNER:-65532:65532}"
        ;;
      "stat -L -c '%u:%g' /home/nonroot/.gradle")
        printf '%s\n' "${MOCK_CACHE_OWNER:-65532:65532}"
        ;;
      *) exit 1 ;;
    esac
    ;;
  logs)
    printf 'READY\n'
    if [[ "${MOCK_SIGTERM_HOOK:-1}" == "1" ]]; then
      printf 'SHUTDOWN_HOOK_RAN\n'
    fi
    ;;
  kill)
    sig=""
    for arg in "$@"; do
      case "${arg}" in
        --signal=*) sig="${arg#--signal=}" ;;
      esac
    done
    printf '%s\n' "${sig}" >"${MOCK_STATE:-/tmp/mock-sig}"
    exit 0
    ;;
  wait)
    sig=""
    if [[ -f "${MOCK_STATE:-/tmp/mock-sig}" ]]; then
      sig="$(cat "${MOCK_STATE:-/tmp/mock-sig}")"
    fi
    case "${sig}" in
      SIGINT) echo "${MOCK_SIGINT_RC:-130}" ;;
      *) echo "${MOCK_SIGTERM_RC:-143}" ;;
    esac
    ;;
  rm) exit 0 ;;
esac
EOF
chmod +x "${mockbin}/docker"

# Matching Java version passes.
PATH="${mockbin}:/usr/bin:/bin" MOCK_JAVA_VER="21.0.9" bash "${SCRIPT}" "example/runtime:21-local" "21" >/dev/null ||
  fail "expected matching JAVA_VERSION=21 to pass"
printf 'PASS: matching JAVA_VERSION passes\n'

# Mismatched Java version fails.
if PATH="${mockbin}:/usr/bin:/bin" MOCK_JAVA_VER="17.0.15" bash "${SCRIPT}" "example/runtime:21-local" "21" >/dev/null 2>&1; then
  fail "expected mismatched JAVA_VERSION (17 vs 21) to fail"
fi
printf 'PASS: mismatched JAVA_VERSION fails\n'

# Omitting expected Java version still passes (backward compatible).
PATH="${mockbin}:/usr/bin:/bin" MOCK_JAVA_VER="17.0.15" bash "${SCRIPT}" "example/runtime:local" >/dev/null ||
  fail "expected omitting expected Java version to stay backward compatible"
printf 'PASS: omitting expected Java version stays backward compatible\n'

# Wrong cache directory ownership fails for sbt, maven, and gradle.
for tool in sbt maven gradle; do
  if PATH="${mockbin}:/usr/bin:/bin" MOCK_TOOL="${tool}" MOCK_CACHE_OWNER="0:0" bash "${SCRIPT}" "example/runtime:21-local" "21" >/dev/null 2>&1; then
    fail "${tool}: expected non-65532 cache directory ownership to fail"
  fi
  PATH="${mockbin}:/usr/bin:/bin" MOCK_TOOL="${tool}" bash "${SCRIPT}" "example/runtime:21-local" "21" >/dev/null ||
    fail "${tool}: expected matching 65532:65532 cache directory ownership to pass"
done
printf 'PASS: cache directory ownership verified for sbt, maven, and gradle\n'

if PATH="${mockbin}:/usr/bin:/bin" MOCK_SEED_STATUS=1 bash "${SCRIPT}" "example/runtime:21-local" "21" >/dev/null 2>&1; then
  fail "expected an sbt image that does not copy its read-only cache to fail"
fi
printf 'PASS: an sbt image must copy its read-only cache into HOME\n'

if PATH="${mockbin}:/usr/bin:/bin" MOCK_HOME_MODE=755 bash "${SCRIPT}" "example/runtime:21-local" "21" >/dev/null 2>&1; then
  fail "expected an sbt image whose home is closed to other users to fail"
fi
printf 'PASS: an sbt image must keep its home open to any user\n'

if PATH="${mockbin}:/usr/bin:/bin" MOCK_SIGTERM_RC=137 bash "${SCRIPT}" "example/runtime:21-local" "21" >/dev/null 2>&1; then
  fail "expected SIGTERM exit code other than 143 to fail"
fi
printf 'PASS: SIGTERM must exit 143\n'

if PATH="${mockbin}:/usr/bin:/bin" MOCK_SIGTERM_HOOK=0 bash "${SCRIPT}" "example/runtime:21-local" "21" >/dev/null 2>&1; then
  fail "expected missing shutdown hook output on SIGTERM to fail"
fi
printf 'PASS: SIGTERM must run the JVM shutdown hook\n'

if PATH="${mockbin}:/usr/bin:/bin" MOCK_STATE="${tmpdir}/sig" MOCK_SIGINT_RC=137 bash "${SCRIPT}" "example/runtime:21-local" "21" >/dev/null 2>&1; then
  fail "expected SIGINT exit code other than 130 to fail"
fi
printf 'PASS: SIGINT must exit 130\n'

if PATH="${mockbin}:/usr/bin:/bin" MOCK_STDIN_OK=0 bash "${SCRIPT}" "example/runtime:21-local" "21" >/dev/null 2>&1; then
  fail "expected broken stdin pipe to fail"
fi
printf 'PASS: stdin pipe must stay open\n'
