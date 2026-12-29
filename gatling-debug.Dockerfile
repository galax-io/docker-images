# syntax=docker/dockerfile:1
# Parameterized debug image built from a runtime image.
# Adds git, jq, netcat, procps for troubleshooting (curl comes from base-jdk).
#
# Build examples:
#   docker build --build-arg RUNTIME_IMAGE=galaxioteam/gatling-sbt-runtime -f gatling-debug.Dockerfile .
#   docker build --build-arg RUNTIME_IMAGE=galaxioteam/gatling-maven-runtime -f gatling-debug.Dockerfile .
#   docker build --build-arg RUNTIME_IMAGE=galaxioteam/gatling-gradle-runtime -f gatling-debug.Dockerfile .

ARG RUNTIME_IMAGE=galaxioteam/gatling-sbt-runtime
ARG RUNTIME_VERSION
ARG RUNTIME_REF=${RUNTIME_IMAGE}:${RUNTIME_VERSION}


FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c AS debug-tools

SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]

RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    apt-get update && \
    apt-get install -y --no-install-recommends \
      git \
      jq \
      netcat-openbsd \
      procps

# Collect binaries and their shared library dependencies.
# Everything under /debug-root/usr/ — avoids conflict with /lib -> usr/lib symlink in target image.
RUN libdir="/debug-root/usr/lib/$(uname -m)-linux-gnu" && \
    mkdir -p /debug-root/usr/bin "${libdir}" /debug-root/usr/share && \
    cp -L /usr/bin/git  /debug-root/usr/bin/git  && \
    cp -L /usr/bin/jq   /debug-root/usr/bin/jq   && \
    cp -L /usr/bin/nc   /debug-root/usr/bin/nc   && \
    ln -sf nc /debug-root/usr/bin/netcat          && \
    cp -L /usr/bin/ps   /debug-root/usr/bin/ps   && \
    cp -a /usr/lib/git-core /debug-root/usr/lib/git-core && \
    cp -a /usr/share/git-core /debug-root/usr/share/git-core && \
    for bin in /debug-root/usr/bin/jq \
               /debug-root/usr/bin/nc   /debug-root/usr/bin/ps \
               /debug-root/usr/bin/git  /debug-root/usr/lib/git-core/git-remote-http; do \
      ldd "${bin}" 2>/dev/null \
        | awk '/=>[[:space:]]\// { print $3 }' \
        | while read -r lib; do \
            if [ -f "${lib}" ]; then \
              cp -nL "${lib}" "${libdir}/"; \
            fi; \
          done; \
    done && \
    for bin in git jq nc ps; do \
      test -x "/debug-root/usr/bin/${bin}" || { echo "MISSING: ${bin}" >&2; exit 1; }; \
    done && \
    test -x /debug-root/usr/lib/git-core/git-remote-https


FROM ${RUNTIME_REF}

ARG IMAGE_REVISION=unknown
ARG IMAGE_CREATED=unknown

LABEL maintainer="Galaxio Team"
LABEL authors="i.akhaltsev"
LABEL org.opencontainers.image.description="Gatling debug image. Adds git, jq, netcat, procps for troubleshooting (curl comes from base-jdk)."
LABEL org.opencontainers.image.source="https://github.com/galax-io/docker-images"
LABEL org.opencontainers.image.revision="${IMAGE_REVISION}"
LABEL org.opencontainers.image.created="${IMAGE_CREATED}"

COPY --from=debug-tools --link /debug-root/usr/ /usr/

USER nonroot:nonroot

RUN test -d /usr/share/git-core/templates && \
    test "$(stat -c '%u:%g' /usr/bin/git /usr/bin/jq /usr/bin/nc /usr/bin/ps /usr/share/git-core/templates | sort -u)" = "0:0" && \
    ! ldd /usr/lib/git-core/git-remote-https 2>&1 | grep -q "not found" && \
    ( /usr/lib/git-core/git-remote-https >/dev/null 2>&1; test $? -ne 127 ) && \
    out="$(git init /tmp/git-check 2>&1)" && rm -rf /tmp/git-check && \
    ! printf '%s\n' "${out}" | grep -qi "templates not found" && \
    (nc -h 2>&1 || true) | grep -qi "usage" && \
    java --version && curl --version && git --version && jq --version && ps --version && galaxio version
