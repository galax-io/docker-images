# syntax=docker/dockerfile:1
# Parameterized runtime image built from a builder image.
# Pass BUILDER_IMAGE and BUILDER_TOOL to customize per build tool chain.
#
# Build examples:
#   docker build --build-arg BUILDER_IMAGE=galaxioteam/gatling-sbt-builder --build-arg BUILDER_TOOL=sbt -f gatling-runtime.Dockerfile .
#   docker build --build-arg BUILDER_IMAGE=galaxioteam/gatling-maven-builder --build-arg BUILDER_TOOL=maven -f gatling-runtime.Dockerfile .
#   docker build --build-arg BUILDER_IMAGE=galaxioteam/gatling-gradle-builder --build-arg BUILDER_TOOL=gradle -f gatling-runtime.Dockerfile .

ARG BUILDER_IMAGE=galaxioteam/gatling-sbt-builder
ARG BUILDER_TOOL=sbt
ARG BUILDER_VERSION
ARG BUILDER_REF=${BUILDER_IMAGE}:${BUILDER_VERSION}

FROM ${BUILDER_REF}

ARG IMAGE_REVISION=unknown
ARG IMAGE_CREATED=unknown

LABEL maintainer="Galaxio Team"
LABEL authors="i.akhaltsev"
LABEL org.opencontainers.image.description="Gatling runtime image. Inherits warmed build tool caches from builder."
LABEL org.opencontainers.image.source="https://github.com/galax-io/docker-images"
LABEL org.opencontainers.image.revision="${IMAGE_REVISION}"
LABEL org.opencontainers.image.created="${IMAGE_CREATED}"

ARG BUILDER_TOOL

ENV BUILDER_TOOL=${BUILDER_TOOL}

COPY --link --chmod=0755 resources/runtime-entrypoint.sh /usr/local/bin/runtime-entrypoint.sh

ENTRYPOINT ["/usr/local/bin/runtime-entrypoint.sh"]
CMD ["echo \"Run: docker run <image> '<command>' (e.g. 'sbt Gatling/test', 'mvn gatling:test', 'gradle gatlingRun')\""]
