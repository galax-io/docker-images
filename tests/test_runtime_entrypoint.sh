#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Hermetic suite for resources/runtime-entrypoint.sh.

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
SCRIPT="${REPO_ROOT}/resources/runtime-entrypoint.sh"

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  exit 1
}

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT INT TERM

[[ "$(bash "${SCRIPT}" 'echo hello')" == "hello" ]] || fail "single-string command must run in bash"
printf 'PASS: single-string command runs in bash\n'

[[ "$(bash "${SCRIPT}" "cd '${tmpdir}' && pwd")" == "$(CDPATH='' cd "${tmpdir}" && pwd)" ]] ||
  fail "compound shell command must work"
printf 'PASS: compound shell command works\n'

set +e
bash "${SCRIPT}" 'exit 7'
rc=$?
set -e
[[ "${rc}" -eq 7 ]] || fail "expected exit code 7, got ${rc}"
printf 'PASS: non-zero exit code is preserved\n'

[[ "$(bash "${SCRIPT}" printf '%s:%s\n' a b)" == "a:b" ]] || fail "multi-arg exec must work"
printf 'PASS: multi-arg execution works\n'

bash "${SCRIPT}" || fail "zero arguments must exit 0"
printf 'PASS: zero arguments exit 0\n'

ready="${tmpdir}/ready"
done_file="${tmpdir}/done"
child_script="${tmpdir}/child.sh"
cat >"${child_script}" <<EOF
#!/usr/bin/env bash
trap 'sleep 0.2; echo hooked > "${done_file}"; exit 143' TERM
echo ready > "${ready}"
while true; do
  sleep 0.1
done
EOF
chmod +x "${child_script}"

set +e
bash "${SCRIPT}" "cd '${tmpdir}' && '${child_script}'" &
ep_pid=$!
for _ in $(seq 1 50); do
  [[ -f "${ready}" ]] && break
  sleep 0.05
done
[[ -f "${ready}" ]] || fail "child process did not become ready"
kill -TERM "${ep_pid}"
wait "${ep_pid}"
rc=$?
set -e

[[ -f "${done_file}" && "$(cat "${done_file}")" == "hooked" ]] || fail "SIGTERM handler did not finish before exit"
[[ "${rc}" -eq 143 ]] || fail "expected exit code 143 on SIGTERM, got ${rc}"
printf 'PASS: SIGTERM is forwarded and waits for child exit code 143\n'
