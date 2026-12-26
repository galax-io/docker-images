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
ARG PICATINNY_VERSION=1.31.0
ARG GALAXIO_CLI_VERSION=0.22.0
# SHA256 checksum of galaxio-cli binary release for verification.
# See: https://github.com/galax-io/galaxio-cli/releases/download/v${GALAXIO_CLI_VERSION}/checksums.txt
ARG GALAXIO_CLI_CHECKSUM=c0f3a1c2c21030406bef16a14933e1b176020f440a2b964b1332e0e79b268d92

# Maven warmup stage
FROM maven:3.10.2-eclipse-temurin-27@sha256:f290c21ed5f807f94c4d9cb4bfd7d73fa2be3b3905ee508130352935eea0e23f AS warmup-maven-17
FROM maven:3.10.2-eclipse-temurin-27@sha256:f290c21ed5f807f94c4d9cb4bfd7d73fa2be3b3905ee508130352935eea0e23f AS warmup-maven-21
FROM warmup-maven-${JAVA_VERSION} AS warmup-maven

ARG GATLING_VERSION

ENV MAVEN_OPTS="-Djava.awt.headless=true -Dfile.encoding=UTF-8" \
    MAVEN_CONFIG=/root/.m2 \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    TZ=UTC

COPY --chmod=0755 resources/maven-warmup.sh /root/maven-warmup.sh
RUN /root/maven-warmup.sh "${GATLING_VERSION}" && rm -f /root/maven-warmup.sh

# Gradle warmup stage
FROM gradle:9.9.4-jdk17@sha256:b1519855caf683f916cbcc89eabf01fd83ee711ab8a7dcbfd0104ffb605f9436 AS warmup-gradle-17
FROM gradle:9.9.4-jdk21@sha256:19299915aea1616dbc8d366516f60ca5f7c0d6f150b36146c9ba00bb801e2ed2 AS warmup-gradle-21
FROM warmup-gradle-${JAVA_VERSION} AS warmup-gradle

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

# sbt warmup stage
FROM sbtscala/scala-sbt:eclipse-temurin-27.0.1.0_2.x@sha256:5b7f91ad2c7b85ce381a0a47b6f72a8d2b62a743d3e3d50869348cfea4394607 AS warmup-sbt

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

USER root
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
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

COPY --chmod=0755 resources/sbt-warmup.sh /home/sbtuser/sbt-warmup.sh
RUN /home/sbtuser/sbt-warmup.sh \
      "${SBT_VERSION}" \
      "${GATLING_VERSION}" \
      "${PICATINNY_VERSION}" \
      "${GATLING_SBT_VERSION}" && \
    find /home/sbtuser/.sbt/ -name "*.lock" -type f -delete && \
    find /home/sbtuser/.cache/ -name "*.lock" -type f -delete && \
    rm -f /home/sbtuser/sbt-warmup.sh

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
COPY --from=warmup-sbt --link /usr/share/sbt/ /usr/share/sbt/
COPY --from=warmup-sbt --link /usr/share/scala/ /usr/share/scala/
COPY --from=warmup-sbt --link /usr/local/bin/sbt /usr/local/bin/sbt
COPY --from=warmup-sbt --link --chown=65532:65532 /home/sbtuser/.sbt/ /home/nonroot/.sbt/
COPY --from=warmup-sbt --link --chown=65532:65532 /home/sbtuser/.cache/ /home/nonroot/.cache/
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
RUN sbt --version && scala --version && galaxio version

FROM tool-${BUILDER_TOOL}
