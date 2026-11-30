#!/bin/bash
# SPDX-License-Identifier: Apache-2.0

# `java` of galaxio-agent-builder (/usr/local/bin/java). In a sandbox of OpenShell the proxy signs the TLS of the
# package registries with its own authority, which the JDK's trust store does not hold: the JVM gets a copy of the
# store with that authority, and HOME as its home, through JDK_JAVA_OPTIONS, which every JVM it starts reads too.
# JAVA_TOOL_OPTIONS is the caller's and stays as it is. Without that authority the JDK runs as it is.
#
# GALAXIO_JDK_HOME and GALAXIO_SANDBOX_CA name the JDK and the authority for tests.

set -euo pipefail

jdk="${GALAXIO_JDK_HOME:-/opt/java/openjdk}"
authority="${GALAXIO_SANDBOX_CA:-/run/openshell-supervisor-ca/material/ca.crt}"

if [[ -r "${authority}" ]]; then
  # A store of one authority: another authority makes another.
  sum="$(sha256sum <"${authority}" 2>/dev/null || shasum -a 256 <"${authority}")"
  store="${TMPDIR:-/tmp}/galaxio-java-cacerts-${sum:0:16}"
  if [[ ! -s "${store}" ]]; then
    fresh="$(mktemp "${store}.XXXXXX")"
    trap 'rm -f "${fresh}"' EXIT
    # The JDK's store is read only for all but root: the copy must take the authority.
    cat "${jdk}/lib/security/cacerts" >"${fresh}"
    if ! said="$("${jdk}/bin/keytool" -importcert -noprompt -alias galaxio-sandbox-proxy -file "${authority}" \
      -keystore "${fresh}" -storepass changeit 2>&1)"; then
      printf '%s\n' "${said}" >&2
      exit 1
    fi
    # Whole or not at all: JVMs that start side by side each make their own and take the last.
    mv -f "${fresh}" "${store}"
    trap - EXIT
  fi
  option="-Djavax.net.ssl.trustStore=${store}"
  if [[ " ${JDK_JAVA_OPTIONS:-} " != *" ${option} "* ]]; then
    export JDK_JAVA_OPTIONS="${JDK_JAVA_OPTIONS:+${JDK_JAVA_OPTIONS} }${option} -Djavax.net.ssl.trustStorePassword=changeit"
  fi
  # The JVM takes its home from the password database, the image's, which the sandbox keeps from the call: the call's is
  # HOME, where sbt, Maven and Gradle then keep what they fetch.
  if [[ -n "${HOME:-}" && " ${JDK_JAVA_OPTIONS} " != *" -Duser.home="* ]]; then
    export JDK_JAVA_OPTIONS="${JDK_JAVA_OPTIONS} -Duser.home=\"${HOME}\""
  fi
  # A JVM listens on an IPv6 socket, as the address ::ffff:127.0.0.1, which the sandbox refuses: no Gradle daemon nor a
  # test's local server could start. On IPv4 it listens on 127.0.0.1.
  if [[ " ${JDK_JAVA_OPTIONS} " != *" -Djava.net.preferIPv4Stack="* ]]; then
    export JDK_JAVA_OPTIONS="${JDK_JAVA_OPTIONS} -Djava.net.preferIPv4Stack=true"
  fi
fi

exec "${jdk}/bin/java" "$@"
