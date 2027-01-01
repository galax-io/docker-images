#!/usr/bin/env bash
# Smoke test for gatling-runtime container images.
# Usage: tests/test_runtime_smoke.sh <image> [expected-java-major]
# Verifies: non-root UID (65532), build tool reachability, entrypoint resolution, and optional Java version.

set -euo pipefail

IMAGE="${1:-${IMAGE:-}}"
EXPECTED_JAVA_VERSION="${2:-${EXPECTED_JAVA_VERSION:-}}"
if [[ -z "$IMAGE" ]]; then
  echo "Usage: $0 <image> [expected-java-major]" >&2
  exit 1
fi

PASS=0
FAIL=0

pass() {
  echo "PASS: $1"
  PASS=$((PASS + 1))
}
fail() {
  echo "FAIL: $1"
  FAIL=$((FAIL + 1))
}

echo "Smoke-testing image: $IMAGE"
echo ""

# Pull image only when not already present locally (avoids registry pulls for locally loaded images).
if ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  docker pull "$IMAGE" >/dev/null 2>&1
fi

# Test 1: container runs as non-root user (UID 65532 = nonroot)
UID_OUTPUT=$(docker run --rm "$IMAGE" "id -u")
if [[ "$UID_OUTPUT" == "65532" ]]; then
  pass "non-root UID (65532)"
else
  fail "expected UID 65532, got: ${UID_OUTPUT}"
fi

# Test 2: build tool reachable (auto-detect sbt / mvn / gradle)
TOOL=""
BUILD_TOOL_OK=false
if docker run --rm "$IMAGE" "sbt --version" >/dev/null 2>&1; then
  pass "sbt reachable"
  TOOL="sbt"
  BUILD_TOOL_OK=true
elif docker run --rm "$IMAGE" "mvn --version" >/dev/null 2>&1; then
  pass "mvn reachable"
  TOOL="maven"
  BUILD_TOOL_OK=true
elif docker run --rm "$IMAGE" "gradle --version" >/dev/null 2>&1; then
  pass "gradle reachable"
  TOOL="gradle"
  BUILD_TOOL_OK=true
fi
if ! $BUILD_TOOL_OK; then
  fail "no build tool (sbt/mvn/gradle) reachable"
fi

# Test 3: entrypoint resolves cleanly (container exits 0)
if docker run --rm "$IMAGE" "exit 0" >/dev/null 2>&1; then
  pass "entrypoint resolves"
else
  fail "entrypoint did not resolve cleanly"
fi

# Test 4 (optional): Java major version matches build-arg JAVA_VERSION
if [[ -n "$EXPECTED_JAVA_VERSION" ]]; then
  JAVA_VER_LINE=$(docker run --rm "$IMAGE" "java --version" 2>&1 | head -n 1 || true)
  if [[ "$JAVA_VER_LINE" =~ (^|[[:space:]])${EXPECTED_JAVA_VERSION}(\.|-|$) ]]; then
    pass "java version matches ${EXPECTED_JAVA_VERSION} (${JAVA_VER_LINE})"
  else
    fail "expected java major ${EXPECTED_JAVA_VERSION}, got: ${JAVA_VER_LINE}"
  fi
fi

# Test 5: warmed cache directories are owned by 65532:65532
case "${TOOL}" in
  sbt) cache_dirs="/home/nonroot/.sbt /home/nonroot/.cache" ;;
  maven) cache_dirs="/home/nonroot/.m2" ;;
  gradle) cache_dirs="/home/nonroot/.gradle" ;;
  *) cache_dirs="" ;;
esac
if [[ -n "${cache_dirs}" ]]; then
  owners="$(docker run --rm "$IMAGE" "stat -L -c '%u:%g' ${cache_dirs}" || true)"
  bad_owner="$(printf '%s\n' "${owners}" | grep -vx '65532:65532' || true)"
  if [[ -n "${owners}" && -z "${bad_owner}" ]]; then
    pass "cache directories owned by 65532:65532 (${cache_dirs})"
  else
    fail "expected 65532:65532 ownership for ${cache_dirs}, got: ${owners}"
  fi
fi

# Test 6 (sbt): a sandbox that runs the image under another UID needs the working directory open to it
if [[ "${TOOL}" == "sbt" ]]; then
  home_mode="$(docker run --rm "$IMAGE" "stat -c '%a' /home/nonroot" || true)"
  if [[ "${home_mode}" == "1777" ]]; then
    pass "/home/nonroot is open to any user, sticky"
  else
    fail "expected mode 1777 for /home/nonroot, got: ${home_mode}"
  fi
fi

if [[ "${TOOL}" == "sbt" ]]; then
  sbt_fixture="$(CDPATH='' cd "$(dirname "$0")" && pwd)/fixtures/sbt"
  ro_output=""
  if ro_output="$(docker run --rm --network=none --read-only --tmpfs /tmp:rw,exec --env HOME=/tmp \
    -v "${sbt_fixture}:/fixture:ro" "$IMAGE" \
    "cp -R /fixture /tmp/project && cd /tmp/project && sbt 'Gatling / compile' && test -f /tmp/.sbt/.seeded" 2>&1)"; then
    pass "read-only root compiles sbt project with copied cache"
  else
    fail "expected sbt to compile offline on a read-only root with HOME=/tmp: ${ro_output}"
  fi
fi

echo ""
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
