#!/usr/bin/env bash

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
SCRIPT="${REPO_ROOT}/scripts/build-agent-runner.sh"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT INT TERM

args_file="${tmpdir}/docker.args"
mkdir -p "${tmpdir}/mockbin"
cat >"${tmpdir}/mockbin/docker" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" > "${args_file}"
EOF
chmod +x "${tmpdir}/mockbin/docker"

# The arguments of the docker call the script makes, one per line, run from another directory.
built() {
  : >"${args_file}"
  (cd "${tmpdir}" && PATH="${tmpdir}/mockbin:/usr/bin:/bin" bash "${SCRIPT}" "$@" >/dev/null)
  cat "${args_file}"
}

expected() {
  printf '%s\n' build --load --file "${REPO_ROOT}/galaxio-agent-runner.Dockerfile" --tag "$1" "${REPO_ROOT}"
}

[[ "$(built)" == "$(expected galaxioteam/galaxio-agent-runner:local)" ]] || fail 'expected a local build of the runner, nothing pushed'
printf 'PASS: the local builder builds the runner under its local tag and pushes nothing\n'

[[ "$(built my-runner:1)" == "$(expected my-runner:1)" ]] || fail 'expected the given tag'
printf 'PASS: the local builder takes a tag\n'

if (cd "${tmpdir}" && PATH="${tmpdir}/mockbin:/usr/bin:/bin" bash "${SCRIPT}" one two >/dev/null 2>&1); then
  fail 'expected two arguments to be refused'
fi
printf 'PASS: the local builder refuses a second argument\n'
