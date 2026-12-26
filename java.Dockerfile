# syntax=docker/dockerfile:1
# base-jdk: stripped Debian base with JDK and galaxio-cli.
# Inherits from galaxioteam/galaxio-cli conceptually (galaxio binary included),
# but uses debian:bookworm-slim as its root — required because build tool scripts
# (sbt, mvn, gradle launcher scripts) need coreutils (uname, dirname, basename, etc.)
# that are absent in distroless images.
ARG JAVA_VERSION=21
ARG GALAXIO_CLI_VERSION=0.22.0

FROM eclipse-temurin:17-jdk-jammy@sha256:163b4478e9f04b27dfa6e0c598fe27727b7bf79b75acd2638cff9d264c258735 AS jdk-17
FROM eclipse-temurin:21-jdk-jammy@sha256:22f88be5b263ffcbe2e2d70eeea13478a6010736146194f0bfb7f68d91d5bbf1 AS jdk-21
FROM jdk-${JAVA_VERSION} AS jdk

ENV LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TZ=UTC

RUN bash -euxo pipefail -c '\
  file_encoding="$(echo "System.out.println(System.getProperty(\"file.encoding\"))" | jshell -s -)"; \
  [ "${file_encoding}" = "UTF-8" ]; \
  javac --version; \
  java --version \
'

# Strip unnecessary JDK parts to reduce layer size
RUN rm -rf \
      /opt/java/openjdk/lib/src.zip \
      /opt/java/openjdk/demo \
      /opt/java/openjdk/man \
      /opt/java/openjdk/jmods


FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c AS downloader

ARG TARGETARCH
ARG GALAXIO_CLI_VERSION
# SHA256 checksums of the galaxio-cli release tar.gz per architecture. Verified before installation.
# Find current checksums at: https://github.com/galax-io/galaxio-cli/releases/download/v{VERSION}/checksums.txt
ARG GALAXIO_CLI_CHECKSUM=c0f3a1c2c21030406bef16a14933e1b176020f440a2b964b1332e0e79b268d92
ARG GALAXIO_CLI_CHECKSUM_ARM64=d7a4fbdc7981a58961d573f1e3c6412b5b8abbe573b4fcdc4199932f4b631dd1

SHELL ["/bin/bash", "-euxo", "pipefail", "-c"]

RUN apt-get update && \
    apt-get install -y --no-install-recommends ca-certificates curl && \
    rm -rf /var/lib/apt/lists/*

RUN case "${TARGETARCH}" in \
      amd64) checksum="${GALAXIO_CLI_CHECKSUM}" ;; \
      arm64) checksum="${GALAXIO_CLI_CHECKSUM_ARM64}" ;; \
      *) echo "unsupported architecture: ${TARGETARCH}" >&2; exit 1 ;; \
    esac && \
    curl -fsSL \
      "https://github.com/galax-io/galaxio-cli/releases/download/v${GALAXIO_CLI_VERSION}/galaxio_${GALAXIO_CLI_VERSION}_linux_${TARGETARCH}.tar.gz" \
      -o /tmp/galaxio.tar.gz && \
    echo "${checksum}  /tmp/galaxio.tar.gz" | sha256sum -c - && \
    tar -xz -C /usr/local/bin -f /tmp/galaxio.tar.gz galaxio && \
    rm /tmp/galaxio.tar.gz && \
    chmod 0555 /usr/local/bin/galaxio && \
    /usr/local/bin/galaxio version


FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c

ARG IMAGE_REVISION=unknown
ARG IMAGE_CREATED=unknown

LABEL maintainer="Galaxio Team"
LABEL authors="i.akhaltsev"
LABEL org.opencontainers.image.title="galaxioteam/base-jdk"
LABEL org.opencontainers.image.description="Stripped Debian base with JDK and galaxio-cli. Foundation for all Gatling builder images."
LABEL org.opencontainers.image.source="https://github.com/galax-io/docker-images"
LABEL org.opencontainers.image.revision="${IMAGE_REVISION}"
LABEL org.opencontainers.image.created="${IMAGE_CREATED}"

ARG GALAXIO_CLI_VERSION

RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    apt-get update && \
    apt-get install -y --no-install-recommends \
      bash \
      ca-certificates \
      curl && \
    rm -rf \
      /usr/share/doc \
      /usr/share/man \
      /usr/share/info \
      /usr/share/locale \
      /usr/share/i18n \
      /var/log/* \
      /tmp/*

COPY --from=downloader /usr/local/bin/galaxio /usr/local/bin/galaxio
COPY --from=jdk --link /opt/java/openjdk/ /opt/java/openjdk/

RUN groupadd --gid 65532 nonroot && \
    useradd --uid 65532 --gid 65532 --create-home --home-dir /home/nonroot --shell /usr/sbin/nologin nonroot

ENV JAVA_HOME=/opt/java/openjdk \
    JAVA_OPTS_COMMON="-Dconfig.override_with_env_vars=true -Dfile.encoding=UTF-8" \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    PATH=/opt/java/openjdk/bin:/usr/local/bin:/usr/bin:/bin \
    TZ=UTC

WORKDIR /home/nonroot
USER nonroot:nonroot

RUN java --version && javac --version && galaxio version
