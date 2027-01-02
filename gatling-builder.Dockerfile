# syntax=docker/dockerfile:1
# Unified Gatling builder image parameterized by BUILDER_TOOL (sbt, maven, gradle).

ARG JAVA_VERSION=21
ARG BASE_VERSION
ARG BASE_IMAGE=galaxioteam/base-jdk
ARG BASE_REF=${BASE_IMAGE}:${JAVA_VERSION}-${BASE_VERSION}
ARG BUILDER_TOOL
ARG GATLING_VERSION=3.13.5
ARG MAVEN_VERSION=3.9.16
ARG GRADLE_VERSION=8.14.9
ARG SBT_VERSION=1.13.2
ARG SCALA_VERSION=2.13.18
# SHA256 checksum of Scala binary release for verification.
ARG SCALA_CHECKSUM=1834d09fd5c78ec77e9a933ab76c724280a8ec9595a332a6112823787a9ac3e6
ARG GATLING_SBT_VERSION=4.18.1
ARG PICATINNY_VERSION=1.32.1
ARG GALAXIO_CLI_VERSION=0.27.1
# SHA256 checksum of galaxio-cli binary release for verification.
# See: https://github.com/galax-io/galaxio-cli/releases/download/v${GALAXIO_CLI_VERSION}/checksums.txt
ARG GALAXIO_CLI_CHECKSUM=ac660eb5a97cb088547c024e34b89215db81463b02116a6bdfe0a8c4b4c1f1e2
ARG GALAXIO_CLI_CHECKSUM_ARM64=5503b16707a0ca486d35e1f8008d51234a4ec7cf72fd8912478564f015432b0e

# Maven warmup stage: caches are JVM artifacts, so it runs on the build platform rather than under emulation.
FROM --platform=$BUILDPLATFORM maven:3.9.16-eclipse-temurin-17@sha256:1a352420f7aba21f5ad08df31bab55f74c013fb491f1ae8ab1dd7ff9ed698584 AS warmup-maven-17
FROM --platform=$BUILDPLATFORM maven:3.9.16-eclipse-temurin-21@sha256:99e61abcff91a9b1333463bd8451fb18495d6eba9250ac66a338b518f8278320 AS warmup-maven-21
FROM --platform=$BUILDPLATFORM warmup-maven-${JAVA_VERSION} AS warmup-maven

ARG GATLING_VERSION

ENV MAVEN_OPTS="-Djava.awt.headless=true -Dfile.encoding=UTF-8" \
    MAVEN_CONFIG=/root/.m2 \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TZ=UTC

COPY --chmod=0755 resources/maven-warmup.sh /root/maven-warmup.sh
RUN /root/maven-warmup.sh "${GATLING_VERSION}" && rm -f /root/maven-warmup.sh

# Gradle warmup stage: caches are JVM artifacts, so it runs on the build platform rather than under emulation.
FROM --platform=$BUILDPLATFORM gradle:8.14.9-jdk17@sha256:0da1c6e88b4ecd8bb23aeb8969dff86067e20370e7a8c6cf8dcd1d005d077401 AS warmup-gradle-17
FROM --platform=$BUILDPLATFORM gradle:8.14.9-jdk21@sha256:443da3d1fae2b4da2f4ca1e2de1d232bed1efa8180a4d6788a32ce966d38f4b9 AS warmup-gradle-21
FROM --platform=$BUILDPLATFORM warmup-gradle-${JAVA_VERSION} AS warmup-gradle

ARG GATLING_VERSION

ENV HOME=/home/gradle \
    GRADLE_USER_HOME=/home/gradle/.gradle \
    GRADLE_OPTS="-Djava.awt.headless=true -Dfile.encoding=UTF-8" \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TZ=UTC

USER gradle
WORKDIR /home/gradle

COPY --chmod=0755 resources/gradle-warmup.sh /home/gradle/gradle-warmup.sh
RUN /home/gradle/gradle-warmup.sh "${GATLING_VERSION}" && rm -f /home/gradle/gradle-warmup.sh

# sbt warmup stage: the caches and distributions it leaves are JVM artifacts, so it runs on the build platform
# rather than under emulation.
FROM --platform=$BUILDPLATFORM sbtscala/scala-sbt:eclipse-temurin-21.0.13.1_2_1.13.2_2.13.18@sha256:cba0b9a677b76c3005cfc88365b017ddd48284ac7ea1962e2770f03d94cbf46c AS warmup-sbt

ARG SBT_VERSION
ARG SCALA_VERSION
ARG SCALA_CHECKSUM
ARG GATLING_VERSION
ARG GATLING_SBT_VERSION
ARG PICATINNY_VERSION
ARG GALAXIO_CLI_VERSION
ARG GALAXIO_CLI_CHECKSUM
ARG GALAXIO_CLI_CHECKSUM_ARM64
ARG BUILDARCH

ENV HOME=/home/sbtuser \
    SBT_HOME=/home/sbtuser/.sbt \
    COURSIER_CACHE=/home/sbtuser/.cache/coursier/v1 \
    SBT_OPTS="-Dsbt.ci=true \
              -Dfile.encoding=UTF-8 \
              -Dsbt.boot.directory=/home/sbtuser/.sbt/boot \
              -Dsbt.global.base=/home/sbtuser/.sbt \
              -Dcoursier.cache=/home/sbtuser/.cache/coursier/v1"

USER root
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
RUN case "${BUILDARCH}" in \
      amd64) checksum="${GALAXIO_CLI_CHECKSUM}" ;; \
      arm64) checksum="${GALAXIO_CLI_CHECKSUM_ARM64}" ;; \
      *) echo "unsupported architecture: ${BUILDARCH}" >&2; exit 1 ;; \
    esac && \
    curl -fsSL \
      "https://github.com/galax-io/galaxio-cli/releases/download/v${GALAXIO_CLI_VERSION}/galaxio_${GALAXIO_CLI_VERSION}_linux_${BUILDARCH}.tar.gz" \
      -o /tmp/galaxio.tar.gz && \
    echo "${checksum}  /tmp/galaxio.tar.gz" | sha256sum -c - && \
    tar -xz -C /usr/local/bin -f /tmp/galaxio.tar.gz galaxio && \
    chmod 0755 /usr/local/bin/galaxio && \
    rm -f /tmp/galaxio.tar.gz && \
    curl -fsSL \
      "https://github.com/scala/scala/releases/download/v${SCALA_VERSION}/scala-${SCALA_VERSION}.tgz" \
      -o /tmp/scala.tgz && \
    echo "${SCALA_CHECKSUM}  /tmp/scala.tgz" | sha256sum -c - && \
    tar -xz -C /usr/share -f /tmp/scala.tgz && \
    mv "/usr/share/scala-${SCALA_VERSION}" /usr/share/scala && \
    rm -f /tmp/scala.tgz

USER sbtuser
WORKDIR /home/sbtuser

COPY --chmod=0755 resources/sbt-warmup.sh /home/sbtuser/sbt-warmup.sh
RUN /home/sbtuser/sbt-warmup.sh \
      "${SBT_VERSION}" \
      "${GATLING_VERSION}" \
      "${PICATINNY_VERSION}" \
      "${GATLING_SBT_VERSION}" && \
    find /home/sbtuser/.sbt/ -name "*.lock" -type f -delete && \
    find /home/sbtuser/.cache/ -name "*.lock" -type f -delete && \
    rm -rf /home/sbtuser/.cache/sbt/rt && \
    rm -f /home/sbtuser/sbt-warmup.sh

USER root
ARG TARGETARCH
RUN case "${TARGETARCH}" in \
      amd64) sbtn=sbtn-x86_64-pc-linux ;; \
      arm64) sbtn=sbtn-aarch64-pc-linux ;; \
      *) echo "unsupported architecture: ${TARGETARCH}" >&2; exit 1 ;; \
    esac && \
    test -x "/usr/share/sbt/bin/${sbtn}" && \
    find /usr/share/sbt/bin -name "sbtn-*" ! -name "${sbtn}" -type f -delete

# Shared builder base stage
FROM ${BASE_REF} AS base-builder

ARG IMAGE_REVISION=unknown
ARG IMAGE_CREATED=unknown
ARG BUILDER_TOOL

LABEL maintainer="Galaxio Team"
LABEL authors="i.akhaltsev"
LABEL org.opencontainers.image.title="galaxioteam/gatling-${BUILDER_TOOL}-builder"
LABEL org.opencontainers.image.source="https://github.com/galax-io/docker-images"
LABEL org.opencontainers.image.revision="${IMAGE_REVISION}"
LABEL org.opencontainers.image.created="${IMAGE_CREATED}"

ENV HOME=/home/nonroot \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TZ=UTC

WORKDIR /home/nonroot
USER nonroot:nonroot

# Maven builder stage
FROM base-builder AS tool-maven
LABEL org.opencontainers.image.description="Builder image for Gatling Maven projects with warmed local repository."
COPY --from=warmup-maven --link /usr/share/maven/ /usr/share/maven/
COPY --from=warmup-maven --link --chown=65532:65532 /root/.m2/ /home/nonroot/.m2/
ENV MAVEN_HOME=/usr/share/maven \
    MAVEN_CONFIG=/home/nonroot/.m2 \
    MAVEN_OPTS="-Djava.awt.headless=true -Dfile.encoding=UTF-8" \
    PATH=/opt/java/openjdk/bin:/usr/share/maven/bin:/usr/local/bin:/usr/bin:/bin
RUN mvn --version && galaxio version

# Gradle builder stage
FROM base-builder AS tool-gradle
LABEL org.opencontainers.image.description="Builder image for Gatling Gradle projects with warmed Gradle caches."
COPY --from=warmup-gradle --link /opt/gradle/ /opt/gradle/
COPY --from=warmup-gradle --link --chown=65532:65532 /home/gradle/.gradle/ /home/nonroot/.gradle/
ENV GRADLE_HOME=/opt/gradle \
    GRADLE_USER_HOME=/home/nonroot/.gradle \
    GRADLE_OPTS="-Djava.awt.headless=true -Dfile.encoding=UTF-8" \
    PATH=/opt/java/openjdk/bin:/opt/gradle/bin:/usr/local/bin:/usr/bin:/bin
RUN gradle --version && galaxio version

# sbt builder stage
FROM base-builder AS tool-sbt
LABEL org.opencontainers.image.description="Builder image for Gatling Scala/SBT projects with warmed Coursier and SBT caches."
USER root
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    apt-get update && \
    apt-get install -y --no-install-recommends git && \
    rm -rf /usr/share/doc /usr/share/man /usr/share/locale /var/log/*
USER nonroot:nonroot
COPY --from=warmup-sbt --link /usr/share/sbt/ /usr/share/sbt/
COPY --from=warmup-sbt --link /usr/share/scala/ /usr/share/scala/
COPY --from=warmup-sbt --link /usr/local/bin/sbt /usr/local/libexec/sbt
COPY --link --chmod=0755 resources/sbt-wrapper.sh /usr/local/bin/sbt
COPY --from=warmup-sbt --link --chown=65532:65532 /home/sbtuser/.sbt/ /opt/sbt-cache/.sbt/
COPY --from=warmup-sbt --link --chown=65532:65532 /home/sbtuser/.cache/ /opt/sbt-cache/.cache/
ENV SBT_HOME=/home/nonroot/.sbt \
    COURSIER_CACHE=/home/nonroot/.cache/coursier/v1 \
    SCALA_HOME=/usr/share/scala \
    JAVA_OPTS_COMMON="-Dconfig.override_with_env_vars=true -Dfile.encoding=UTF-8" \
    SBT_OPTS="-Dconfig.override_with_env_vars=true \
              -Dfile.encoding=UTF-8 \
              -Dsbt.rootdir=true \
              -Dsbt.ci=true \
              -Dsbt.boot.directory=/home/nonroot/.sbt/boot \
              -Dsbt.global.base=/home/nonroot/.sbt \
              -Dcoursier.cache=/home/nonroot/.cache/coursier/v1" \
    GATLING_JAVA_OPTS="-Dconfig.override_with_env_vars=true \
                       -Dfile.encoding=UTF-8 \
                       -XX:+HeapDumpOnOutOfMemoryError \
                       -XX:InitialRAMPercentage=50.0 \
                       -XX:MaxRAMPercentage=80.0 \
                       -XX:+UseG1GC" \
    PATH=/opt/java/openjdk/bin:/usr/local/bin:/usr/share/scala/bin:/usr/bin:/bin
RUN --mount=type=bind,source=resources/sbt-rt-stub.sh,target=/tmp/sbt-rt-stub.sh \
    export HOME=/tmp && \
    rm -rf /home/nonroot/.sbt /home/nonroot/.cache && \
    ln -s /opt/sbt-cache/.sbt /home/nonroot/.sbt && \
    ln -s /opt/sbt-cache/.cache /home/nonroot/.cache && \
    export HOME=/home/nonroot && \
    chmod 1777 /home/nonroot && \
    /tmp/sbt-rt-stub.sh /usr/share/sbt/bin/sbt-launch.jar && \
    sbt --version && scala --version && galaxio version && git --version

FROM tool-${BUILDER_TOOL}
