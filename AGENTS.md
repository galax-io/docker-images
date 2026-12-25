# docker-images — Agent Guide

Docker images for Galaxio Gatling load testing and for the SDLC's agent calls, published to Docker Hub under `galaxioteam/`.

## Role

Maintainer of the images: the Gatling chain, and the workflows that build and publish them.

The principles of this repository are in `.specify/memory/constitution.md`.

## Stack

Dockerfiles built with BuildKit; bash scripts and hermetic bash test suites; GitHub Actions workflows. Gatling on sbt, Maven and Gradle, Java 17 and 21; `galaxio-cli` for the sbt warmup. Versions are the `ARG` defaults of the Dockerfiles and the `env:` blocks of the build workflows.

## Structure

`java.Dockerfile`, `gatling-*.Dockerfile` -> the Gatling chain; `resources/` -> files the builds copy in (sbt warmup); `.github/scripts/` -> the BuildKit helper and the SPDX check; `.github/workflows/` -> builds, release and checks; `scripts/` -> the checks of the rules files and of the Spec Kit kit, the hook installer; `tests/` -> test suites and the Gatling projects of the simulation runs (`fixtures/`); `catalog-info.yaml` -> catalog entry and relations.

## Architecture

`build.yml`, on a push to `main` or a `v*` tag:

```
prepare-release → build-jdk [17, 21] → build-chains [sbt, maven, gradle] × [17, 21]
                                         each chain: builder → runtime → debug
```

`pull-request-build.yml` builds base-jdk and writes nothing to Docker Hub; the Gatling chain and its smoke tests run only when the workflow is started by hand, which pushes SHA tags.

## Test Model

The test rules are the constitution's Principle VII; this is how each layer runs.

| Layer | What it covers | Run |
|---|---|---|
| script | hermetic bash suites with stubbed binaries: BuildKit helper, sbt warmup, SPDX headers, pull request workflow, simulation run, integration commands, Spec Kit kit, worktree hook | the tests of `.ai-sdlc/verification.yaml` |
| image build | the last `RUN` of each Dockerfile proves its tools | the build workflows |
| runtime smoke | a runtime image: UID 65532, build tool, entrypoint | `tests/test_runtime_smoke.sh <image>`; the build workflows |
| integration | a pulled image of any role | `tests/test_integration.sh <image> [image-type]` |
| simulation | `BasicSimulation` of `tests/fixtures/<tool>` in a runtime image, against a server the simulation starts itself; red when it did not run or its request failed | `tests/run_gatling_simulation.sh <image> <tool>`; `build.yml`; `pull-request-build.yml` started by hand |

A change is done when the build and the tests of `.ai-sdlc/verification.yaml` pass and the jobs of `lefthook.yml`, the formatters and linters, find nothing; run them by hand where the hook does not run. The file is the one place of the commands: they are not repeated here; those that need an image are in `README.md`, "How to test an image".

## Boundaries

**Always:** preserve backward compat for published public APIs and any downstream consumers. `*.Dockerfile` = dependency truth, `.github/workflows/` = CI/release truth.

**Ask first**, when the task or its spec does not already say so: a new or upgraded dependency, a breaking change of a published API or a serialized format, a change of how a release is built or published, a licence change; here also a renamed image or tag scheme, and a change of the environment variables, of the paths in `/home/nonroot` or of the runtime `ENTRYPOINT`. Others depend on these, and a published version cannot be taken back. With no one to answer, leave that part undone and say so in the answer.

**Never:** push images to Docker Hub from a pull request build.

## Release

The maintainer releases from `galax-io/galaxio-sdlc-backlog`. This repository has no `release-build.yml`, so `scripts/release-build.sh <milestone>` gives it no version; `scripts/release.sh docker-images [vX.Y.Z]` tags it, and the pushed tag starts `build.yml`.

What a release publishes: the images and tags under `galaxioteam/` on Docker Hub and a GitHub Release; its notes come from `mikepenz/release-changelog-builder-action` (`.github/changelog/release-changelog-builder.json`). A push to `main` cuts no release, but moves the `<java>` tags of the Gatling images.

## Image Hierarchy

Every Gatling image `FROM` the previous. Never break this chain.

```
debian:bookworm-slim             (java.Dockerfile adds the JDK and a checksum-verified galaxio-cli release)
└── galaxioteam/base-jdk         (java.Dockerfile)              × java 17, 21
    ├── gatling-sbt-builder  → gatling-sbt-runtime  → gatling-sbt-debug
    ├── gatling-maven-builder→ gatling-maven-runtime→ gatling-maven-debug
    └── gatling-gradle-builder→gatling-gradle-runtime→gatling-gradle-debug
```

The chain: 6 Dockerfiles → 20 image tags. The chain starts at `debian:bookworm-slim`; `galaxioteam/galaxio` is not a parent of any image here. Builders warm dependency caches (Coursier/.sbt, .m2, .gradle) so containers don't re-download at runtime.

## Conventions

- Docker skills: `docker-syntax-dockerfile`, `docker-syntax-buildkit`, `docker-syntax-multistage`, `docker-impl-build-optimization`, `docker-impl-cicd`, `docker-errors-build`
- `# syntax=docker/dockerfile:1` at top of every Dockerfile
- `COPY --link` with `--chown=65532:65532` (numeric only — `--link` can't resolve named users like `nonroot:nonroot`)
- `RUN --mount=type=cache,target=/var/cache/apt,sharing=locked` for apt
- Warmup stage = `FROM` official tool image (`maven:`, `gradle:`, `sbtscala/`) — never `FROM debian:bookworm-slim` with JDK copied in, never `FROM base-jdk AS jdk-src` + `COPY` into the warmup
- Strip docs, man and locale in final stages; leave no JDK `src.zip`, `demo` or `man` in an image
- nonroot uid/gid `65532` everywhere: `--chown`, `useradd`, `USER`
- Shell scripts: `set -euo pipefail`, shellcheck-clean
- Version bumps: update Dockerfile `ARG` defaults + `env:` blocks in both `build.yml` and `pull-request-build.yml`
- CI builds go through `.github/scripts/buildkit-build.sh`, not `docker build`
