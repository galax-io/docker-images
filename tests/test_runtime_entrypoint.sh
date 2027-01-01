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

set +e
usage_err="$(bash "${SCRIPT}" 2>&1)"
rc=$?
set -e
[[ "${rc}" -eq 2 && "${usage_err}" == *"Usage:"* ]] || fail "zero arguments must print usage and exit 2, got rc=${rc} err=${usage_err}"
printf 'PASS: zero arguments print usage and exit 2\n'

arg_info="$(bash "${SCRIPT}" 'printf "%s:%s\n" "$#" "$0"' </dev/null)"
[[ "${arg_info}" == "0:bash" ]] || fail "single-string command must see \$#=0 and \$0=bash, got: ${arg_info}"
printf 'PASS: single-string command preserves \$#=0 and \$0=bash\n'

stdin_out="$(printf 'hello-stdin\n' | bash "${SCRIPT}" 'cat')"
[[ "${stdin_out}" == "hello-stdin" ]] || fail "stdin pipe must stay open, got: ${stdin_out}"
printf 'PASS: stdin pipe stays open in non-TTY mode\n'

ready="${tmpdir}/ready"
done_file="${tmpdir}/done"
child_script="${tmpdir}/child.sh"
cat >"${child_script}" <<EOF
#!/usr/bin/env bash
trap 'sleep 0.2; echo hooked > "${done_file}"; exit 143' TERM
trap 'sleep 0.2; echo int-hooked > "${done_file}"; exit 130' INT
echo ready > "${ready}"
while true; do
  sleep 0.1
done
EOF
chmod +x "${child_script}"

set +e
bash "${SCRIPT}" "cd '${tmpdir}' && '${child_script}'; echo SHOULD_NOT_RUN" </dev/null >"${tmpdir}/term.out" &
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
! grep -qF 'SHOULD_NOT_RUN' "${tmpdir}/term.out" || fail "compound command must not continue after SIGTERM"
printf 'PASS: SIGTERM is forwarded, stops compound command, and exits 143\n'

rm -f "${ready}" "${done_file}"
set +e
bash "${SCRIPT}" "${child_script}" </dev/null &
ep_pid=$!
for _ in $(seq 1 50); do
  [[ -f "${ready}" ]] && break
  sleep 0.05
done
[[ -f "${ready}" ]] || fail "child process did not become ready for multi-arg SIGTERM"
kill -TERM "${ep_pid}"
wait "${ep_pid}"
rc=$?
set -e

[[ -f "${done_file}" && "$(cat "${done_file}")" == "hooked" ]] || fail "multi-arg SIGTERM handler did not finish"
[[ "${rc}" -eq 143 ]] || fail "expected exit code 143 on multi-arg SIGTERM, got ${rc}"
printf 'PASS: multi-arg SIGTERM is forwarded and exits 143\n'

rm -f "${ready}" "${done_file}"
set +e
set -m
bash "${SCRIPT}" "cd '${tmpdir}' && '${child_script}'" </dev/null &
ep_pid=$!
set +m
for _ in $(seq 1 50); do
  [[ -f "${ready}" ]] && break
  sleep 0.05
done
[[ -f "${ready}" ]] || fail "child process did not become ready for SIGINT"
kill -INT "${ep_pid}"
wait "${ep_pid}"
rc=$?
set -e

[[ -f "${done_file}" && "$(cat "${done_file}")" == "int-hooked" ]] || fail "SIGINT handler did not finish before exit"
[[ "${rc}" -eq 130 ]] || fail "expected exit code 130 on SIGINT, got ${rc}"
printf 'PASS: SIGINT is forwarded and waits for child exit code 130\n'

gc_ready="${tmpdir}/gc_ready"
gc_done="${tmpdir}/gc_done"
grandchild_script="${tmpdir}/grandchild.sh"
cat >"${grandchild_script}" <<EOF
#!/usr/bin/env bash
trap 'sleep 0.3; echo gc-hooked > "${gc_done}"; exit 0' TERM
echo ready > "${gc_ready}"
while true; do
  sleep 0.1
done
EOF
chmod +x "${grandchild_script}"

set +e
bash "${SCRIPT}" "'${grandchild_script}' & sleep 10" </dev/null &
ep_pid=$!
for _ in $(seq 1 50); do
  [[ -f "${gc_ready}" ]] && break
  sleep 0.05
done
[[ -f "${gc_ready}" ]] || fail "grandchild process did not become ready"
kill -TERM "${ep_pid}"
wait "${ep_pid}"
rc=$?
set -e

[[ -f "${gc_done}" && "$(cat "${gc_done}")" == "gc-hooked" ]] || fail "entrypoint exited before forked grandchild finished"
[[ "${rc}" -eq 143 ]] || fail "expected exit code 143 on grandchild SIGTERM, got ${rc}"
printf 'PASS: SIGTERM waits for forked grandchild in process group before exiting 143\n'
