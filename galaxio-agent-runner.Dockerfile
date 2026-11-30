# syntax=docker/dockerfile:1
# check=error=true
# galaxio-agent-runner: the image of an agent call's sandbox in the Galaxio SDLC (BCKLG-1063). It holds git, gh and the
# harnesses' CLIs at the versions the engine runs, with the helpers a CLI's package keeps beside it. Each archive is
# checked before it is opened: Claude Code's and Codex's by the SHA-512 of the engine's lockfile, agy's by the SHA-512
# of its release manifest. It holds no build tool of anyone's repositories: galaxio-agent-builder, or your own image
# FROM this one, brings those. It stands outside the Gatling chain and has no java in it.
# It sets no WORKDIR, ENTRYPOINT or CMD: the sandbox keeps /sandbox as its workspace and gives its own command.

# Pinned by the digest of its index, which holds amd64 and arm64.
ARG BASE=nvcr.io/nvidia/base/ubuntu:24.04@sha256:8b39ffabffe34dbd03644f0d92e82587681bca5ced1cf762a9c9d6523e177b17
# The engine runs the CLIs of exactly these versions.
ARG CLAUDE_VERSION=0.3.326
ARG CLAUDE_CODE_VERSION=2.1.326
ARG CODEX_VERSION=0.169.0
# agy's version and the release directory its manifest names, one build of it.
ARG AGY_VERSION=1.5.20
ARG AGY_RELEASE=1.5.20-6722198040346624

# What fetches the CLIs; nothing of it but what a later stage copies reaches the image.
FROM ${BASE} AS fetch
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
RUN --mount=type=cache,id=noble-apt-cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,id=noble-apt-lists,target=/var/lib/apt/lists,sharing=locked \
    apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl openssl
# `fetched URL FILE INTEGRITY`: over HTTPS alone, and the file passes only when its SHA-512 is INTEGRITY, written as a
# lockfile writes it (`sha512-<base64>`) or as a release manifest does (hex).
COPY --chmod=0755 <<'EOF' /usr/local/bin/fetched
#!/bin/bash
set -euo pipefail
curl --fail --silent --show-error --location --retry 5 --retry-all-errors --proto '=https' --tlsv1.2 --output "$2" "$1"
case "$3" in
  sha512-*) test "sha512-$(openssl dgst -sha512 -binary "$2" | base64 -w0)" = "$3" ;;
  *) echo "$3  $2" | sha512sum --check --strict --quiet ;;
esac
EOF

# A stage per CLI: they are fetched side by side, and a new version of one fetches that one alone.
FROM fetch AS claude
ARG TARGETARCH
ARG CLAUDE_VERSION
ARG CLAUDE_X64_INTEGRITY=sha512-WMhDY07gk2O0E8FXTbrVYmPjSLFaYPDCPwsNueVxm6vZ7ek+lPaKuOMAxTb1K07TzSmTOexoWeX2Y9VrbVDMpw==
ARG CLAUDE_ARM64_INTEGRITY=sha512-nYVN8jCcH490DCXIvby7rllzQFxLzKeKClfo2u/yv7mx3ipZQv344caULL/amwZ8w8GUzYyZ8hnS6pI9goSq+A==
RUN <<'EOF'
set -euo pipefail
case "${TARGETARCH}" in
  amd64) arch=x64 integrity="${CLAUDE_X64_INTEGRITY}" ;;
  arm64) arch=arm64 integrity="${CLAUDE_ARM64_INTEGRITY}" ;;
  *) echo "no Claude Code CLI for ${TARGETARCH}" >&2; exit 1 ;;
esac
fetched "https://registry.npmjs.org/@anthropic-ai/claude-agent-sdk-linux-${arch}/-/claude-agent-sdk-linux-${arch}-${CLAUDE_VERSION}.tgz" /tmp/claude.tgz "${integrity}"
tar -xzf /tmp/claude.tgz -C /tmp
install -D -m 0755 /tmp/package/claude /out/claude
EOF

FROM fetch AS codex
ARG TARGETARCH
ARG CODEX_VERSION
ARG CODEX_X64_INTEGRITY=sha512-o05NyAOCDygSPRo1yinzxvkRSdmsZyBD9E7mbpmjRanSfM8lypqWtQgEo4XfNkwhuCR2aFu8mlGOsQGFXVbVww==
ARG CODEX_ARM64_INTEGRITY=sha512-NZ/DaQUpcQmxmqee7Z9uC1rzw3GhSbooawcaTe1LN5Yk+WlinUKGdTXJgClRT/9ogQEEM9TWxYzvxPfj5G/xFg==
# Beside the CLI the package keeps its code-mode host and, on its own PATH, ripgrep. Its Linux sandbox and its voice
# host stay out: the engine turns the first off, and no call speaks.
RUN <<'EOF'
set -euo pipefail
case "${TARGETARCH}" in
  amd64) arch=x64 integrity="${CODEX_X64_INTEGRITY}" triple=x86_64-unknown-linux-musl ;;
  arm64) arch=arm64 integrity="${CODEX_ARM64_INTEGRITY}" triple=aarch64-unknown-linux-musl ;;
  *) echo "no Codex CLI for ${TARGETARCH}" >&2; exit 1 ;;
esac
fetched "https://registry.npmjs.org/@openai/codex/-/codex-${CODEX_VERSION}-linux-${arch}.tgz" /tmp/codex.tgz "${integrity}"
tar -xzf /tmp/codex.tgz -C /tmp
vendor="/tmp/package/vendor/${triple}"
install -D -m 0755 "${vendor}/bin/codex" /out/codex
install -D -m 0755 "${vendor}/bin/codex-code-mode-host" /out/codex-code-mode-host
install -D -m 0755 "${vendor}/codex-path/rg" /out/rg
EOF

# agy's archive holds one binary, `antigravity`. The URL and the checksum of each platform are those of the release
# manifest of AGY_VERSION (https://antigravity.google/cli/install.sh reads it).
FROM fetch AS agy
ARG TARGETARCH
ARG AGY_RELEASE
ARG AGY_X64_SHA512=18f3e9fde2aa605762b1b0950915fa6675ec19c2fbc207119ef20b1e8ff02ff6a85e5c7b90e3db44004127dc32bd0b5da717284624d339b7c559a143a30f2f4c
ARG AGY_ARM64_SHA512=03b1ead36217ab57eb10ab7ddeb2957133da12011b8b579786419a35c51a94757a66240af2cbd0e6de20a29020f9c8447d46baf8e812330f3f351e247f3755df
RUN <<'EOF'
set -euo pipefail
case "${TARGETARCH}" in
  amd64) archive=linux-x64/cli_linux_x64.tar.gz checksum="${AGY_X64_SHA512}" ;;
  arm64) archive=linux-arm/cli_linux_arm64.tar.gz checksum="${AGY_ARM64_SHA512}" ;;
  *) echo "no agy CLI for ${TARGETARCH}" >&2; exit 1 ;;
esac
fetched "https://storage.googleapis.com/antigravity-public/antigravity-cli/${AGY_RELEASE}/${archive}" /tmp/agy.tgz "${checksum}"
tar -xzf /tmp/agy.tgz -C /tmp antigravity
install -D -m 0755 /tmp/antigravity /out/agy
EOF

FROM ${BASE}

LABEL maintainer="Galaxio Team"
LABEL org.opencontainers.image.title="galaxioteam/galaxio-agent-runner"
LABEL org.opencontainers.image.description="Sandbox image of an agent call in the Galaxio SDLC: git, gh, Claude Code, Codex and agy."

# git and gh from the base's packages. The user is nonroot, in no group but its own: the base's user 1000 is in `sudo`
# and others.
RUN --mount=type=cache,id=noble-apt-cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,id=noble-apt-lists,target=/var/lib/apt/lists,sharing=locked \
    apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates 'git=1:2.43.0*' 'gh=2.45.0*' \
 && rm -rf /usr/share/doc /usr/share/man /usr/share/info /usr/share/locale /var/log/* /tmp/* \
 && groupadd --gid 65532 nonroot \
 && useradd --no-log-init --uid 65532 --gid 65532 --create-home --home-dir /home/nonroot --shell /bin/bash nonroot

# The CLIs are root's files at the paths the sandbox's network rules name, not links to elsewhere.
COPY --from=claude /out/claude /usr/local/bin/claude
COPY --from=codex /out/codex /usr/local/bin/codex
COPY --from=codex /out/codex-code-mode-host /usr/local/bin/codex-code-mode-host
COPY --from=codex /out/rg /usr/local/bin/rg
COPY --from=agy /out/agy /usr/local/bin/agy

USER nonroot:nonroot

# The build fails unless the user is the one promised and every tool runs, the CLIs at their versions.
ARG CLAUDE_CODE_VERSION
ARG CODEX_VERSION
ARG AGY_VERSION
RUN <<'EOF'
#!/bin/bash
set -euo pipefail
test "$(id -u):$(id -g):$(id -G)" = 65532:65532:65532
test "$(claude --version)" = "${CLAUDE_CODE_VERSION} (Claude Code)"
test "$(HOME=/tmp codex --version)" = "codex-cli ${CODEX_VERSION}"
test -x /usr/local/bin/codex-code-mode-host
test "$(HOME=/tmp agy --version)" = "${AGY_VERSION}"
# What the checks wrote.
rm -rf /tmp/.codex /tmp/.gemini
rg --version
git --version
gh --version
EOF
