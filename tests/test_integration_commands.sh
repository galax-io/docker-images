#!/usr/bin/env bash

# Hermetic tests of tests/test_integration.sh: the build tool of every image type gets its whole command. The stub
# docker runs a runtime image's command through ENTRYPOINT ["/bin/bash", "-c"] and any other image's as it is.

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

mkdir "${WORK}/bin"
cat >"${WORK}/bin/docker" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1" == run ]] || exit 0
shift 2
image="$1"
shift
case "${image}" in
  *-runtime) exec /bin/bash -c "$@" ;;
  *) exec "$@" ;;
esac
EOF
cat >"${WORK}/bin/timeout" <<'EOF'
#!/usr/bin/env bash
shift
exec "$@"
EOF
cat >"${WORK}/bin/id" <<'EOF'
#!/usr/bin/env bash
echo 65532
EOF
cat >"${WORK}/bin/build-tool" <<'EOF'
#!/usr/bin/env bash
printf '%s %s\n' "$(basename "$0")" "$*" >>"${STUB_LOG}"
[[ "${STUB_MODE}" == works ]]
EOF
chmod +x "${WORK}"/bin/*
for tool in java sbt mvn gradle; do ln -s build-tool "${WORK}/bin/${tool}"; done

integration() {
  : >"${WORK}/log"
  STUB_LOG="${WORK}/log" STUB_MODE="$1" PATH="${WORK}/bin:${PATH}" \
    bash "${REPO_ROOT}/tests/test_integration.sh" "an-image-$2" "$2" >"${WORK}/output" 2>&1 </dev/null
}

for case in 'jdk|java -version' \
  'sbt-builder|sbt --version' 'maven-builder|mvn --version' 'gradle-builder|gradle --version' \
  'sbt-runtime|sbt --version' 'maven-runtime|mvn --version' 'gradle-runtime|gradle --version'; do
  type="${case%%|*}"
  integration works "${type}" || fail "${type}: a working image fails: $(cat "${WORK}/output")"
  [[ "$(cat "${WORK}/log")" == "${case#*|}" ]] || fail "${type}: ran '$(cat "${WORK}/log")', not '${case#*|}'"
  if integration broken "${type}"; then fail "${type}: an image whose build tool fails passes"; fi
  printf 'PASS: %s runs %s\n' "${type}" "${case#*|}"
done
