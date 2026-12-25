# syntax=docker/dockerfile:1
# check=error=true
# galaxio-agent-builder: galaxio-agent-runner with the base toolchains of the Galaxio SDLC's repositories (BCKLG-1063):
# Java (a JDK, sbt, Maven, Gradle), Go with golangci-lint, TypeScript (Node.js, TypeScript, bun), Python through uv,
# ruff, shellcheck, shfmt, OpenTofu, yq, jv and a C toolchain. Each is pinned, and each archive is checked before it is opened.
# A tenant names it as the image of its calls' sandboxes (`spec.sandbox.image`), and its commands fetch their packages
# from the registries the tenant opens (`spec.sandbox.packages`). It stands outside the Gatling chain.
# It sets no WORKDIR, ENTRYPOINT or CMD: the sandbox keeps /sandbox as its workspace and gives its own command.

# The runner it stands on: the local build here (scripts/build-agent-runner.sh), another by the build argument.
ARG RUNNER_IMAGE=galaxioteam/galaxio-agent-runner:local
# The JDK is Temurin's, on the runner's Ubuntu release. Pinned by the digest of its index, which holds amd64 and arm64.
ARG JDK=eclipse-temurin:25-jdk-noble@sha256:4ddc1a8bdaf283421df5487411aff10b797ccf1e06a339041005114c8f489b5c
ARG JAVA_VERSION=25
ARG SBT_VERSION=1.13.2
ARG MAVEN_VERSION=3.9.16
ARG GRADLE_VERSION=9.9.3
ARG GO_VERSION=1.27.4
ARG GOLANGCI_VERSION=2.15.0
ARG NODE_VERSION=26.13.1
ARG TYPESCRIPT_VERSION=7.0.2
ARG BUN_VERSION=1.4.5
ARG UV_VERSION=0.13.10
ARG PYTHON_VERSION=3.15.2
ARG RUFF_VERSION=0.17.6
ARG SHELLCHECK_VERSION=0.11.0
ARG SHFMT_VERSION=3.14.1
ARG TOFU_VERSION=1.13.1
ARG YQ_VERSION=4.55.1
ARG JV_VERSION=0.7.0
ARG BASE=nvcr.io/nvidia/base/ubuntu:24.04@sha256:8b39ffabffe34dbd03644f0d92e82587681bca5ced1cf762a9c9d6523e177b17

FROM ${JDK} AS jdk

# What fetches the tools; nothing of it but what a later stage copies reaches the image.
FROM ${BASE} AS fetch
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
RUN --mount=type=cache,id=noble-apt-cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,id=noble-apt-lists,target=/var/lib/apt/lists,sharing=locked \
    apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl unzip xz-utils
# `fetched URL FILE CHECKSUM`: over HTTPS alone, and the file passes only when its SHA-256 (64 hex digits) or SHA-512
# (128) is the publisher's.
COPY --chmod=0755 <<'EOF' /usr/local/bin/fetched
#!/bin/bash
set -euo pipefail
curl --fail --silent --show-error --location --retry 5 --retry-all-errors --proto '=https' --tlsv1.2 --output "$2" "$1"
case "${#3}" in
  64) echo "$3  $2" | sha256sum --check --strict --quiet ;;
  128) echo "$3  $2" | sha512sum --check --strict --quiet ;;
  *) echo "fetched: no checksum for $1" >&2; exit 1 ;;
esac
EOF

# A stage per tool: they are fetched side by side, and a new version of one fetches that one alone. Each checksum is the
# publisher's: a file beside the release, or the digest of the release's asset.
FROM fetch AS sbt
ARG SBT_VERSION
ARG SBT_SHA256=074d603e6ffded274e59d90e717de785c6912538b477e84f2443124eecb65025
RUN <<'EOF'
set -euo pipefail
fetched "https://github.com/sbt/sbt/releases/download/v${SBT_VERSION}/sbt-${SBT_VERSION}.tgz" /tmp/sbt.tgz "${SBT_SHA256}"
mkdir -p /out
tar -xzf /tmp/sbt.tgz -C /out
EOF

FROM fetch AS maven
ARG MAVEN_VERSION
ARG MAVEN_SHA512=831a8591fe20c8243b1dbe7d71e3244f31d1665b0804b2e825e38cbbe5ce0cafb8338851f90780735568773e0a6cd07bbec107cda0b896b008b861075358b6f6
RUN <<'EOF'
set -euo pipefail
fetched "https://repo.maven.apache.org/maven2/org/apache/maven/apache-maven/${MAVEN_VERSION}/apache-maven-${MAVEN_VERSION}-bin.tar.gz" /tmp/maven.tgz "${MAVEN_SHA512}"
mkdir -p /out
tar -xzf /tmp/maven.tgz -C /tmp
mv "/tmp/apache-maven-${MAVEN_VERSION}" /out/maven
EOF

FROM fetch AS gradle
ARG GRADLE_VERSION
ARG GRADLE_SHA256=4f2135b741f272acc88c168a52202a0a63fceee0cd61ee753da79694cd2b1e4b
RUN <<'EOF'
set -euo pipefail
fetched "https://services.gradle.org/distributions/gradle-${GRADLE_VERSION}-bin.zip" /tmp/gradle.zip "${GRADLE_SHA256}"
mkdir -p /out
unzip -q /tmp/gradle.zip -d /tmp
mv "/tmp/gradle-${GRADLE_VERSION}" /out/gradle
EOF

FROM fetch AS go
ARG TARGETARCH
ARG GO_VERSION
ARG GO_X64_SHA256=7226736c2339719cda28fbf3a54d71aa63bcefe376e98cef00034268dab24840
ARG GO_ARM64_SHA256=3392582988a273a87ab5043ee1b2c9c17a2c3c00580bf9326c47a2e0aaaeac92
ARG GOLANGCI_VERSION
ARG GOLANGCI_X64_SHA256=9b7fe6a6bf6334b98decf8d86b11415ea7889afdabdd1959fdce23af2a9ebcea
ARG GOLANGCI_ARM64_SHA256=b4d8f17068b35ee6060cc2f69a16fb48740d706fbba81661c318649c114a6998
RUN <<'EOF'
set -euo pipefail
case "${TARGETARCH}" in
  amd64) go="${GO_X64_SHA256}" golangci="${GOLANGCI_X64_SHA256}" ;;
  arm64) go="${GO_ARM64_SHA256}" golangci="${GOLANGCI_ARM64_SHA256}" ;;
  *) echo "no Go for ${TARGETARCH}" >&2; exit 1 ;;
esac
fetched "https://go.dev/dl/go${GO_VERSION}.linux-${TARGETARCH}.tar.gz" /tmp/go.tgz "${go}"
fetched "https://github.com/golangci/golangci-lint/releases/download/v${GOLANGCI_VERSION}/golangci-lint-${GOLANGCI_VERSION}-linux-${TARGETARCH}.tar.gz" /tmp/golangci.tgz "${golangci}"
mkdir -p /out
tar -xzf /tmp/go.tgz -C /out
tar -xzf /tmp/golangci.tgz -C /tmp
install -m 0755 "/tmp/golangci-lint-${GOLANGCI_VERSION}-linux-${TARGETARCH}/golangci-lint" /out/golangci-lint
EOF

FROM fetch AS node
ARG TARGETARCH
ARG NODE_VERSION
ARG NODE_X64_SHA256=5c063e46bab0fbc1c17cc445d7ff129cbdcd0471be6ed83b6ab864f8143bc864
ARG NODE_ARM64_SHA256=89e1853138db51e8b82d3e98ba9c0d3f2956a28e5e55ea1b7e12d25aae92d5dd
RUN <<'EOF'
set -euo pipefail
case "${TARGETARCH}" in
  amd64) arch=x64 checksum="${NODE_X64_SHA256}" ;;
  arm64) arch=arm64 checksum="${NODE_ARM64_SHA256}" ;;
  *) echo "no Node.js for ${TARGETARCH}" >&2; exit 1 ;;
esac
fetched "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-${arch}.tar.xz" /tmp/node.txz "${checksum}"
mkdir -p /out
tar -xJf /tmp/node.txz -C /tmp
mv "/tmp/node-v${NODE_VERSION}-linux-${arch}" /out/node
EOF

FROM fetch AS bun
ARG TARGETARCH
ARG BUN_VERSION
ARG BUN_X64_SHA256=94559b3b528995a49452f9f2404cec74f2efd7d06e0a000a8cd214b02c3666eb
ARG BUN_ARM64_SHA256=18656a3bf0ea5641f5796ae4213b75255579a70a0fded2f337933785568cdf84
RUN <<'EOF'
set -euo pipefail
case "${TARGETARCH}" in
  amd64) arch=x64 checksum="${BUN_X64_SHA256}" ;;
  arm64) arch=aarch64 checksum="${BUN_ARM64_SHA256}" ;;
  *) echo "no bun for ${TARGETARCH}" >&2; exit 1 ;;
esac
fetched "https://github.com/oven-sh/bun/releases/download/bun-v${BUN_VERSION}/bun-linux-${arch}.zip" /tmp/bun.zip "${checksum}"
unzip -q /tmp/bun.zip -d /tmp
install -D -m 0755 "/tmp/bun-linux-${arch}/bun" /out/bun
EOF

# TypeScript from the npm registry, by bun, which checks each package against the registry's integrity.
FROM fetch AS typescript
ARG TYPESCRIPT_VERSION
COPY --from=bun /out/bun /usr/local/bin/bun
RUN <<'EOF'
set -euo pipefail
cd /tmp
BUN_INSTALL_GLOBAL_DIR=/opt/typescript BUN_INSTALL_BIN=/tmp/bin BUN_INSTALL_CACHE_DIR=/tmp/cache \
  bun add --global "typescript@${TYPESCRIPT_VERSION}"
EOF

FROM fetch AS uv
ARG TARGETARCH
ARG UV_VERSION
ARG UV_X64_SHA256=bf65ac1a0af10f92c522d91ac096c7c0a39657647b155577e7836c2cbbb4526c
ARG UV_ARM64_SHA256=14590f644805a6234ffe071154340669e38137f38e60aa9629690119704107d2
RUN <<'EOF'
set -euo pipefail
case "${TARGETARCH}" in
  amd64) triple=x86_64-unknown-linux-gnu checksum="${UV_X64_SHA256}" ;;
  arm64) triple=aarch64-unknown-linux-gnu checksum="${UV_ARM64_SHA256}" ;;
  *) echo "no uv for ${TARGETARCH}" >&2; exit 1 ;;
esac
fetched "https://github.com/astral-sh/uv/releases/download/${UV_VERSION}/uv-${triple}.tar.gz" /tmp/uv.tgz "${checksum}"
tar -xzf /tmp/uv.tgz -C /tmp
install -D -m 0755 "/tmp/uv-${triple}/uv" /out/uv
install -D -m 0755 "/tmp/uv-${triple}/uvx" /out/uvx
EOF

# Python as uv builds it, checked by the sums uv carries.
FROM uv AS python
ARG PYTHON_VERSION
RUN <<'EOF'
set -euo pipefail
UV_PYTHON_INSTALL_DIR=/opt/python UV_CACHE_DIR=/tmp/cache /out/uv python install --no-bin "${PYTHON_VERSION}"
ln -s "$(UV_PYTHON_INSTALL_DIR=/opt/python /out/uv python find --managed-python "${PYTHON_VERSION}")" /opt/python/python3
EOF

FROM fetch AS ruff
ARG TARGETARCH
ARG RUFF_VERSION
ARG RUFF_X64_SHA256=94b33791f48cd54ab35ad673a443a5c001d3e6d87effeaba9899070b700d45f3
ARG RUFF_ARM64_SHA256=d4eea36ee6228f6c6bbcf0aea4ebf66fe0e595eedc6cffe628d7b8ba3623390f
RUN <<'EOF'
set -euo pipefail
case "${TARGETARCH}" in
  amd64) triple=x86_64-unknown-linux-gnu checksum="${RUFF_X64_SHA256}" ;;
  arm64) triple=aarch64-unknown-linux-gnu checksum="${RUFF_ARM64_SHA256}" ;;
  *) echo "no ruff for ${TARGETARCH}" >&2; exit 1 ;;
esac
fetched "https://github.com/astral-sh/ruff/releases/download/${RUFF_VERSION}/ruff-${triple}.tar.gz" /tmp/ruff.tgz "${checksum}"
tar -xzf /tmp/ruff.tgz -C /tmp
install -D -m 0755 "/tmp/ruff-${triple}/ruff" /out/ruff
EOF

FROM fetch AS shell-tools
ARG TARGETARCH
ARG SHELLCHECK_VERSION
ARG SHELLCHECK_X64_SHA256=8c3be12b05d5c177a04c29e3c78ce89ac86f1595681cab149b65b97c4e227198
ARG SHELLCHECK_ARM64_SHA256=12b331c1d2db6b9eb13cfca64306b1b157a86eb69db83023e261eaa7e7c14588
ARG SHFMT_VERSION
ARG SHFMT_X64_SHA256=76e77641faa025814b77f153b29796b8e6fa2fca03e0c76a691608b86c7ea7bf
ARG SHFMT_ARM64_SHA256=5f2db09dae91fca848f7adbdd014632e921a383863a2ad7e0450ad3aba0c6489
RUN <<'EOF'
set -euo pipefail
case "${TARGETARCH}" in
  amd64) arch=x86_64 shellcheck="${SHELLCHECK_X64_SHA256}" shfmt="${SHFMT_X64_SHA256}" ;;
  arm64) arch=aarch64 shellcheck="${SHELLCHECK_ARM64_SHA256}" shfmt="${SHFMT_ARM64_SHA256}" ;;
  *) echo "no shell tools for ${TARGETARCH}" >&2; exit 1 ;;
esac
fetched "https://github.com/koalaman/shellcheck/releases/download/v${SHELLCHECK_VERSION}/shellcheck-v${SHELLCHECK_VERSION}.linux.${arch}.tar.xz" /tmp/shellcheck.txz "${shellcheck}"
fetched "https://github.com/mvdan/sh/releases/download/v${SHFMT_VERSION}/shfmt_v${SHFMT_VERSION}_linux_${TARGETARCH}" /tmp/shfmt "${shfmt}"
tar -xJf /tmp/shellcheck.txz -C /tmp
install -D -m 0755 "/tmp/shellcheck-v${SHELLCHECK_VERSION}/shellcheck" /out/shellcheck
install -m 0755 /tmp/shfmt /out/shfmt
EOF

FROM fetch AS tofu
ARG TARGETARCH
ARG TOFU_VERSION
ARG TOFU_X64_SHA256=378ada19d4bc70c43732004e8159be771b23b9a5afdf059e5f8a2b3fa2c70a69
ARG TOFU_ARM64_SHA256=9c1ef375aa1852db0b2888aa921b640c71f8140d4682aa4fec99378a64fa7dc3
RUN <<'EOF'
set -euo pipefail
case "${TARGETARCH}" in
  amd64) checksum="${TOFU_X64_SHA256}" ;;
  arm64) checksum="${TOFU_ARM64_SHA256}" ;;
  *) echo "no OpenTofu for ${TARGETARCH}" >&2; exit 1 ;;
esac
fetched "https://github.com/opentofu/opentofu/releases/download/v${TOFU_VERSION}/tofu_${TOFU_VERSION}_linux_${TARGETARCH}.tar.gz" /tmp/tofu.tgz "${checksum}"
mkdir -p /tmp/tofu
tar -xzf /tmp/tofu.tgz -C /tmp/tofu
install -D -m 0755 /tmp/tofu/tofu /out/tofu
EOF

FROM fetch AS yq
ARG TARGETARCH
ARG YQ_VERSION
ARG YQ_X64_SHA256=6e92be74575f4a03255b0aff9f7fcba37071a26c955387d4f62ca21ed4e190e9
ARG YQ_ARM64_SHA256=69d0349df0e6b6bcedc7261d4672c09169505fbbbce277e4a20dcec8ee7580e9
RUN <<'EOF'
set -euo pipefail
case "${TARGETARCH}" in
  amd64) checksum="${YQ_X64_SHA256}" ;;
  arm64) checksum="${YQ_ARM64_SHA256}" ;;
  *) echo "no yq for ${TARGETARCH}" >&2; exit 1 ;;
esac
fetched "https://github.com/mikefarah/yq/releases/download/v${YQ_VERSION}/yq_linux_${TARGETARCH}" /tmp/yq "${checksum}"
install -D -m 0755 /tmp/yq /out/yq
EOF

# jv from the Go module proxy, by go install, which checks every module against sum.golang.org.
FROM fetch AS jv
ARG JV_VERSION
COPY --from=go /out/go /usr/local/go
RUN <<'EOF'
set -euo pipefail
GOPATH=/tmp/gopath GOCACHE=/tmp/gocache GOBIN=/out GOTOOLCHAIN=local CGO_ENABLED=0 \
  /usr/local/go/bin/go install "github.com/santhosh-tekuri/jsonschema/cmd/jv@v${JV_VERSION}"
EOF

FROM ${RUNNER_IMAGE}

ARG IMAGE_REVISION=unknown
ARG IMAGE_CREATED=unknown

LABEL maintainer="Galaxio Team"
LABEL org.opencontainers.image.title="galaxioteam/galaxio-agent-builder"
LABEL org.opencontainers.image.description="Sandbox image of an agent call that builds: the Galaxio agent runner with Java, Go, TypeScript, Python, shell, OpenTofu, yq and jv toolchains."
LABEL org.opencontainers.image.source="https://github.com/galax-io/docker-images"
LABEL org.opencontainers.image.revision="${IMAGE_REVISION}"
LABEL org.opencontainers.image.created="${IMAGE_CREATED}"

# A C toolchain (cgo, native modules) and the programs a build's scripts take for granted, from the base's packages.
USER root
RUN --mount=type=cache,id=noble-apt-cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,id=noble-apt-lists,target=/var/lib/apt/lists,sharing=locked \
    apt-get update \
 && apt-get install -y --no-install-recommends 'build-essential=12.10*' 'curl=8.5.0*' 'jq=1.7.1*' 'unzip=6.0*' 'zip=3.0*' 'xz-utils=5.6.1*' \
 && rm -rf /usr/share/doc /usr/share/man /usr/share/info /usr/share/locale /var/log/* /tmp/*

COPY --from=jdk /opt/java/openjdk /opt/java/openjdk
COPY --from=sbt /out/sbt /opt/sbt
COPY --from=maven /out/maven /opt/maven
COPY --from=gradle /out/gradle /opt/gradle
COPY --from=go /out/go /usr/local/go
COPY --from=go /out/golangci-lint /usr/local/bin/golangci-lint
COPY --from=node /out/node /opt/node
COPY --from=bun /out/bun /usr/local/bin/bun
COPY --from=typescript /opt/typescript /opt/typescript
COPY --from=uv /out/uv /out/uvx /usr/local/bin/
COPY --from=python /opt/python /opt/python
COPY --from=ruff /out/ruff /usr/local/bin/
COPY --from=shell-tools /out/shellcheck /out/shfmt /usr/local/bin/
COPY --from=tofu /out/tofu /usr/local/bin/
COPY --from=yq /out/yq /usr/local/bin/
COPY --from=jv /out/jv /usr/local/bin/
# `java` is the wrapper that gives a sandbox's JVM the proxy's authority. No JAVA_HOME is set: the build tools take
# `java` from PATH.
COPY --chmod=0755 resources/agent-java.sh /usr/local/bin/java

# Every tool by name in /usr/local/bin, whatever PATH a sandbox gives its commands. The JDK's other programs lie beside
# the wrapper.
RUN <<'EOF'
#!/bin/bash
set -euo pipefail
for program in /opt/java/openjdk/bin/*; do
  [[ -e "/usr/local/bin/${program##*/}" ]] || ln -s "${program}" "/usr/local/bin/${program##*/}"
done
ln -s /opt/sbt/bin/sbt /opt/maven/bin/mvn /opt/gradle/bin/gradle /usr/local/go/bin/go /usr/local/go/bin/gofmt \
  /opt/node/bin/node /opt/node/bin/npm /opt/node/bin/npx /opt/typescript/node_modules/typescript/bin/tsc /usr/local/bin/
ln -s /usr/local/bin/bun /usr/local/bin/bunx
ln -s /opt/python/python3 /usr/local/bin/python3
ln -s /opt/python/python3 /usr/local/bin/python
EOF
USER nonroot:nonroot

# The build fails unless the user is the runner's and every tool runs at its version. Nothing the checks write stays.
ARG JAVA_VERSION
ARG SBT_VERSION
ARG MAVEN_VERSION
ARG GRADLE_VERSION
ARG GO_VERSION
ARG GOLANGCI_VERSION
ARG NODE_VERSION
ARG TYPESCRIPT_VERSION
ARG BUN_VERSION
ARG UV_VERSION
ARG PYTHON_VERSION
ARG RUFF_VERSION
ARG SHELLCHECK_VERSION
ARG SHFMT_VERSION
ARG TOFU_VERSION
ARG YQ_VERSION
ARG JV_VERSION
RUN <<'EOF'
#!/bin/bash
set -euo pipefail
export HOME=/tmp/check
mkdir -p "${HOME}"
cd "${HOME}"
test "$(id -u):$(id -g):$(id -G)" = 65532:65532:65532
test "$(command -v java)" = /usr/local/bin/java
[[ "$(java -version 2>&1)" == *"version \"${JAVA_VERSION}."* ]]
[[ "$(javac -version)" == "javac ${JAVA_VERSION}."* ]]
test "$(sbt --script-version)" = "${SBT_VERSION}"
[[ "$(mvn --batch-mode --version)" == "Apache Maven ${MAVEN_VERSION} "* ]]
[[ "$(gradle --version --no-daemon)" == *"Gradle ${GRADLE_VERSION}"* ]]
test "$(GOTOOLCHAIN=local go env GOVERSION)" = "go${GO_VERSION}"
gofmt -h 2>/dev/null || test "$?" = 2
[[ "$(golangci-lint --version)" == *"version ${GOLANGCI_VERSION} "* ]]
test "$(node --version)" = "v${NODE_VERSION}"
npm --version
npx --version
test "$(tsc --version)" = "Version ${TYPESCRIPT_VERSION}"
test "$(bun --version)" = "${BUN_VERSION}"
bunx --version
[[ "$(uv --version)" == "uv ${UV_VERSION}"* ]]
uvx --version
test "$(python3 --version)" = "Python ${PYTHON_VERSION}"
test "$(python --version)" = "Python ${PYTHON_VERSION}"
test "$(ruff --version)" = "ruff ${RUFF_VERSION}"
[[ "$(shellcheck --version)" == *"version: ${SHELLCHECK_VERSION}"* ]]
test "$(shfmt --version)" = "v${SHFMT_VERSION}"
[[ "$(tofu version)" == "OpenTofu v${TOFU_VERSION}"* ]]
[[ "$(yq --version)" == *"mikefarah/yq"* && "$(yq --version)" == *"version v${YQ_VERSION}"* ]]
[[ "$(jv --version)" == *" v${JV_VERSION}"* ]]
printf 'int main(void) { return 0; }\n' >main.c
gcc -o main main.c && ./main
make --version
curl --version
jq --version
unzip -v >/dev/null
zip -v >/dev/null
xz --version
cd /
# Java writes under the user's own home whatever HOME says, Node its compile cache under /tmp.
rm -rf "${HOME}" /home/nonroot/.gradle /tmp/hsperfdata_* /tmp/node-compile-cache
EOF
