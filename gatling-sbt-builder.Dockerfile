# syntax=docker/dockerfile:1
ARG JAVA_VERSION=21
ARG BASE_VERSION
ARG BASE_IMAGE=galaxioteam/base-jdk
ARG BASE_REF=${BASE_IMAGE}:${JAVA_VERSION}-${BASE_VERSION}
ARG SBT_VERSION=1.13.2
ARG SCALA_VERSION=2.13.18
# SHA256 checksum of Scala binary release for verification.
ARG SCALA_CHECKSUM=1834d09fd5c78ec77e9a933ab76c724280a8ec9595a332a6112823787a9ac3e6
ARG GATLING_VERSION=3.13.5
ARG GATLING_SBT_VERSION=4.18.1
ARG PICATINNY_VERSION=1.31.0
ARG GALAXIO_CLI_VERSION=0.22.0
# SHA256 checksum of galaxio-cli binary release for verification.
# See: https://github.com/galax-io/galaxio-cli/releases/download/v${GALAXIO_CLI_VERSION}/checksums.txt
ARG GALAXIO_CLI_CHECKSUM=c0f3a1c2c21030406bef16a14933e1b176020f440a2b964b1332e0e79b268d92

# Warmup: official sbt image (has JDK + sbt + scala + bash + curl)
# Uses `galaxio template init` with all plugins (kafka, jdbc, amqp) enabled
# to warm the real dependency graph into Coursier cache
FROM sbtscala/scala-sbt:eclipse-temurin-21.0.13.1_2_1.13.2_2.13.18@sha256:cba0b9a677b76c3005cfc88365b017ddd48284ac7ea1962e2770f03d94cbf46c AS warmup

ARG SBT_VERSION
ARG SCALA_VERSION
ARG SCALA_CHECKSUM
ARG GATLING_VERSION
ARG GATLING_SBT_VERSION
ARG PICATINNY_VERSION
ARG GALAXIO_CLI_VERSION
ARG GALAXIO_CLI_CHECKSUM

ENV HOME=/home/sbtuser \
    SBT_HOME=/home/sbtuser/.sbt \
    COURSIER_CACHE=/home/sbtuser/.cache/coursier/v1 \
    SBT_OPTS="-Dsbt.ci=true \
              -Dfile.encoding=UTF-8 \
              -Dsbt.boot.directory=/home/sbtuser/.sbt/boot \
              -Dsbt.global.base=/home/sbtuser/.sbt \
              -Dcoursier.cache=/home/sbtuser/.cache/coursier/v1"

# The step below writes the galaxio CLI into /usr/local/bin, which only root can write to.
# The line is explicit, not needed: the base image's configuration (field User) already
# says root, so with this base it changes nothing; it keeps the step on root if that
# default ever changes.
# The stage drops to sbtuser right after: the warmup and its caches belong to sbtuser.
# The binary stays in this stage: the final stage copies only sbt, scala and the warmed
# caches from here, and base-jdk (java.Dockerfile) brings its own galaxio.
USER root
RUN curl -fsSL \
      "https://github.com/galax-io/galaxio-cli/releases/download/v${GALAXIO_CLI_VERSION}/galaxio_${GALAXIO_CLI_VERSION}_linux_amd64.tar.gz" \
      -o /tmp/galaxio.tar.gz && \
    echo "${GALAXIO_CLI_CHECKSUM}  /tmp/galaxio.tar.gz" | sha256sum -c - && \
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

COPY --chown=sbtuser:sbtuser resources/sbt-warmup.sh /home/sbtuser/sbt-warmup.sh

RUN chmod +x /home/sbtuser/sbt-warmup.sh && \
    /home/sbtuser/sbt-warmup.sh \
      "${SBT_VERSION}" \
      "${GATLING_VERSION}" \
      "${PICATINNY_VERSION}" \
      "${GATLING_SBT_VERSION}" && \
    find /home/sbtuser/.sbt/ -name "*.lock" -type f -delete && \
    find /home/sbtuser/.cache/ -name "*.lock" -type f -delete


FROM ${BASE_REF}

ARG IMAGE_REVISION=unknown
ARG IMAGE_CREATED=unknown

LABEL maintainer="Galaxio Team"
LABEL authors="i.akhaltsev"
LABEL org.opencontainers.image.title="galaxioteam/gatling-sbt-builder"
LABEL org.opencontainers.image.description="Builder image for Gatling Scala/SBT projects with warmed Coursier and SBT caches."
LABEL org.opencontainers.image.source="https://github.com/galax-io/docker-images"
LABEL org.opencontainers.image.revision="${IMAGE_REVISION}"
LABEL org.opencontainers.image.created="${IMAGE_CREATED}"

# sbt + scala binaries from warmup stage
COPY --from=warmup --link /usr/share/sbt/ /usr/share/sbt/
COPY --from=warmup --link /usr/share/scala/ /usr/share/scala/
COPY --from=warmup --link /usr/local/bin/sbt /usr/local/bin/sbt

# Warmed dependency caches
COPY --from=warmup --link --chown=65532:65532 /home/sbtuser/.sbt/ /home/nonroot/.sbt/
COPY --from=warmup --link --chown=65532:65532 /home/sbtuser/.cache/ /home/nonroot/.cache/

ENV HOME=/home/nonroot \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TZ=UTC \
    SBT_HOME=/home/nonroot/.sbt \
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

WORKDIR /home/nonroot
USER nonroot:nonroot

RUN sbt --version && scala --version && galaxio version
