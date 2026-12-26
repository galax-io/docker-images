# syntax=docker/dockerfile:1
# Parameterized debug image built from a runtime image.
# Adds curl, git, jq, netcat, procps for troubleshooting.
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
      curl \
      git \
      jq \
      netcat-openbsd \
      procps

# Collect binaries and their shared library dependencies.
# Everything under /debug-root/usr/ — avoids conflict with /lib -> usr/lib symlink in target image.
RUN libdir="/debug-root/usr/lib/$(uname -m)-linux-gnu" && \
    mkdir -p /debug-root/usr/bin "${libdir}" /debug-root/usr/share && \
    # Required binaries — fail if any missing
    cp -L /usr/bin/curl /debug-root/usr/bin/curl && \
    cp -L /usr/bin/git  /debug-root/usr/bin/git  && \
    cp -L /usr/bin/jq   /debug-root/usr/bin/jq   && \
    cp -L /usr/bin/nc   /debug-root/usr/bin/nc   && \
    ln -sf nc /debug-root/usr/bin/netcat          && \
    cp -L /usr/bin/ps   /debug-root/usr/bin/ps   && \
    cp -a /usr/lib/git-core /debug-root/usr/lib/git-core && \
    cp -a /usr/share/git-core /debug-root/usr/share/git-core && \
    # Shared libraries — collect from ldd, skip missing gracefully
    for bin in /debug-root/usr/bin/curl /debug-root/usr/bin/jq \
               /debug-root/usr/bin/nc   /debug-root/usr/bin/ps \
               /debug-root/usr/bin/git; do \
      ldd "${bin}" 2>/dev/null \
        | awk '/=>[[:space:]]\// { print $3 }' \
        | while read -r lib; do \
            if [ -f "${lib}" ]; then \
              cp -nL "${lib}" "${libdir}/"; \
            fi; \
          done; \
    done && \
    # Verify all required binaries are present
    for bin in curl git jq nc ps; do \
      test -x "/debug-root/usr/bin/${bin}" || { echo "MISSING: ${bin}" >&2; exit 1; }; \
    done


FROM ${RUNTIME_REF}

ARG IMAGE_REVISION=unknown
ARG IMAGE_CREATED=unknown

LABEL maintainer="Galaxio Team"
LABEL authors="i.akhaltsev"
LABEL org.opencontainers.image.description="Gatling debug image. Adds curl, git, jq, netcat, procps for troubleshooting."
LABEL org.opencontainers.image.source="https://github.com/galax-io/docker-images"
LABEL org.opencontainers.image.revision="${IMAGE_REVISION}"
LABEL org.opencontainers.image.created="${IMAGE_CREATED}"

COPY --from=debug-tools --link --chown=65532:65532 /debug-root/usr/bin/ /usr/bin/
COPY --from=debug-tools --link --chown=65532:65532 /debug-root/usr/lib/ /usr/lib/

USER nonroot:nonroot

RUN curl --version && git --version && jq --version && galaxio version
