#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0

# The local build of galaxio-agent-builder, and the java it puts in front of the JDK.

set -euo pipefail

REPO_ROOT="$(CDPATH='' cd "$(dirname "$0")/.." && pwd)"
SCRIPT="${REPO_ROOT}/scripts/build-agent-builder.sh"
JAVA="${REPO_ROOT}/resources/agent-java.sh"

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
  printf '%s\n' build --load --file "${REPO_ROOT}/galaxio-agent-builder.Dockerfile" \
    --build-arg "RUNNER_IMAGE=$2" --tag "$1" "${REPO_ROOT}"
}

[[ "$(built)" == "$(expected galaxioteam/galaxio-agent-builder:local galaxioteam/galaxio-agent-runner:local)" ]] ||
  fail 'expected a local build on the local runner, nothing pushed'
printf 'PASS: the local builder builds on the local runner under its local tag and pushes nothing\n'

[[ "$(built my-builder:1 my-runner:1)" == "$(expected my-builder:1 my-runner:1)" ]] || fail 'expected the given tag and runner'
printf 'PASS: the local builder takes a tag and a runner\n'

if (cd "${tmpdir}" && PATH="${tmpdir}/mockbin:/usr/bin:/bin" bash "${SCRIPT}" one two three >/dev/null 2>&1); then
  fail 'expected three arguments to be refused'
fi
printf 'PASS: the local builder refuses a third argument\n'

# A JDK of its own: java says what it was given, keytool says it ran and writes the store it was named.
jdk="${tmpdir}/jdk"
mkdir -p "${jdk}/bin" "${jdk}/lib/security" "${tmpdir}/tmp"
printf 'jdk store\n' >"${jdk}/lib/security/cacerts"
cat >"${jdk}/bin/java" <<'EOF'
#!/usr/bin/env bash
printf 'args=%s\n' "$*"
printf 'jdk_options=%s\n' "${JDK_JAVA_OPTIONS-unset}"
printf 'tool_options=%s\n' "${JAVA_TOOL_OPTIONS-unset}"
EOF
cat >"${jdk}/bin/keytool" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"${tmpdir}/keytool.log"
[[ ! -e "${tmpdir}/keytool.fails" ]] || { echo 'keytool says no' >&2; exit 1; }
EOF
chmod +x "${jdk}/bin/java" "${jdk}/bin/keytool"
authority="${tmpdir}/ca.crt"

# Runs the wrapper with the sandbox's authority at $1, over the variables of the rest.
ran() {
  local at="$1"
  shift
  env -i PATH=/usr/bin:/bin TMPDIR="${tmpdir}/tmp" GALAXIO_JDK_HOME="${jdk}" GALAXIO_SANDBOX_CA="${at}" "$@" \
    bash "${JAVA}" -version 'two words'
}

: >"${tmpdir}/keytool.log"
output="$(ran "${authority}" JAVA_TOOL_OPTIONS=-Dkept=1)"
[[ "${output}" == $'args=-version two words\njdk_options=unset\ntool_options=-Dkept=1' ]] ||
  fail "outside a sandbox the JDK runs as it is, got: ${output}"
[[ ! -s "${tmpdir}/keytool.log" ]] || fail 'outside a sandbox no trust store is made'
printf 'PASS: outside a sandbox java runs the JDK as it is\n'

printf 'the proxy authority\n' >"${authority}"
output="$(ran "${authority}" JAVA_TOOL_OPTIONS=-Dkept=1 JDK_JAVA_OPTIONS=-Xmx1g HOME=/call/home)"
store="$(sed -n 's/^jdk_options=-Xmx1g -Djavax.net.ssl.trustStore=\([^ ]*\) -Djavax.net.ssl.trustStorePassword=changeit -Duser.home="\/call\/home" -Djava.net.preferIPv4Stack=true$/\1/p' <<<"${output}")"
[[ -n "${store}" ]] || fail "expected the trust store and the call's home appended to JDK_JAVA_OPTIONS, got: ${output}"
[[ "${store}" == "${tmpdir}/tmp/"* && -s "${store}" ]] || fail "expected the store under TMPDIR, got: ${store}"
grep -qxF 'tool_options=-Dkept=1' <<<"${output}" || fail 'JAVA_TOOL_OPTIONS must be left as given'
grep -qF -- "-file ${authority}" "${tmpdir}/keytool.log" || fail 'expected the authority imported'
[[ "$(cat "${jdk}/lib/security/cacerts")" == 'jdk store' ]] || fail "the JDK's own store must stay"
printf 'PASS: in a sandbox java trusts the proxy authority through JDK_JAVA_OPTIONS\n'

given="-Djavax.net.ssl.trustStore=${store} -Djavax.net.ssl.trustStorePassword=changeit -Duser.home=\"/call/home\" -Djava.net.preferIPv4Stack=true"
again="$(ran "${authority}" "JDK_JAVA_OPTIONS=${given}" HOME=/call/home)"
grep -qxF "jdk_options=${given}" <<<"${again}" || fail "a JVM started by another must not get the options twice, got: ${again}"
homeless="$(ran "${authority}")"
grep -qxF "jdk_options=-Djavax.net.ssl.trustStore=${store} -Djavax.net.ssl.trustStorePassword=changeit -Djava.net.preferIPv4Stack=true" <<<"${homeless}" ||
  fail "without HOME the JVM keeps its own home, got: ${homeless}"
printf 'PASS: in a sandbox java takes HOME as its home\n'
own="$(ran "${authority}" JDK_JAVA_OPTIONS=-Djava.net.preferIPv4Stack=false)"
grep -qF 'preferIPv4Stack=true' <<<"${own}" && fail "the caller's own choice of the network stack must stay, got: ${own}"
printf 'PASS: in a sandbox java listens on IPv4, unless the caller says otherwise\n'
[[ "$(wc -l <"${tmpdir}/keytool.log" | tr -d ' ')" == 1 ]] || fail 'expected the store made once'
printf 'PASS: the store is made once and the options are not repeated\n'

printf 'another authority\n' >"${tmpdir}/other.crt"
touch "${tmpdir}/keytool.fails"
if failed="$(ran "${tmpdir}/other.crt" 2>&1)"; then
  fail 'expected java to fail when the authority cannot be imported'
fi
grep -qF 'keytool says no' <<<"${failed}" || fail "expected keytool's own words, got: ${failed}"
[[ "$(find "${tmpdir}/tmp" -type f | wc -l | tr -d ' ')" == 1 ]] || fail 'expected nothing left of the failed store'
printf 'PASS: a store that cannot be made stops java with the reason and leaves nothing\n'
