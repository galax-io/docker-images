# docker-images — Agent Guide

Docker images for Galaxio Gatling load testing and for the SDLC's agent calls, published to Docker Hub under `galaxioteam/`.

## Role

Maintainer of the images: the Gatling chain, the agent runner and builder, and the workflows that build and publish them.

The principles of this repository are in `.specify/memory/constitution.md`.

## Stack

Dockerfiles built with BuildKit; bash scripts and hermetic bash test suites; GitHub Actions workflows. Gatling on sbt, Maven and Gradle, Java 17 and 21; `galaxio-cli` for the sbt warmup. Versions are the `ARG` defaults of the Dockerfiles and `.github/versions.env`.

## Commands

```bash
# hooks         scripts/install-hooks.sh once per clone (brew install lefthook shfmt shellcheck hadolint); the hook runs lefthook.yml, CI checks the same
# test          rc=0; for t in tests/test_{build_agent_builder,build_agent_runner,buildkit_build,check_inputs,check_spdx_headers,detect_scope,integration_commands,pull_request_build,run_gatling_simulation,runtime_smoke_unit,sbt_warmup,verify_image}.sh scripts/*_test.sh .githooks/*_test.sh; do bash "$t" || rc=1; done; [ "$rc" = 0 ]
# build         scripts/build-agent-runner.sh, then scripts/build-agent-builder.sh
# smoke         tests/test_runtime_smoke.sh <image>
# integration   tests/test_integration.sh <image> [image-type]
# simulation    tests/run_gatling_simulation.sh <runtime image> <sbt|maven|gradle>
```

A change is done when the tests above pass and the jobs of `lefthook.yml`, the formatters and linters, find nothing; run them by hand where the hook does not run. The `# release-check` lines are what the release checks besides: run one when the change touches what it checks.

## Structure

`java.Dockerfile`, `gatling-*.Dockerfile` -> the Gatling chain; `galaxio-agent-runner.Dockerfile`, `galaxio-agent-builder.Dockerfile` -> the agent images; `resources/` -> files the builds copy in (sbt warmup, `java` wrapper); `.github/versions.env` -> shared CI versions and cache ref; `.github/image-budgets.env` -> per-role size, layer, and cache-hit budgets; `.trivyignore.yaml` -> expiring Trivy ignore policy; `.github/actions/` -> composite actions (BuildKit setup, Trivy scan, cosign/SBOM/provenance); `.github/scripts/` -> BuildKit helper, image verification, scope detector, inputs check, and SPDX check; `.github/workflows/` -> builds, reusable `_build-images.yml`, release, scheduled security rescan, and checks; `scripts/` -> local builds of the agent images, the checks of the rules files and of the Spec Kit kit, the hook installer; `tests/` -> test suites and the Gatling projects of the simulation runs (`fixtures/`); `catalog-info.yaml` -> catalog entry and relations.

## Architecture

Both `build.yml` (on `push` to `main` or a `v*` tag) and `pull-request-build.yml` (on `pull_request` or `workflow_dispatch`) run `.github/scripts/detect-scope.sh` and call the reusable workflow `.github/workflows/_build-images.yml`:

```
detect-scope → _build-images:
                 ├── build-jdk [17, 21]
                 ├── build-gatling-chain [changed tools] × [17, 21] (builder → runtime → smoke & simulation → debug)
                 └── build-agent-runner [amd64, arm64] (→ publish-agent-runner on v* tag)
```

BuildKit cache lives in `ghcr.io/galax-io/docker-images-cache`. Pull request builds and plain pushes to `main` build and test changed images locally (via OCI layout and local Docker load) and write nothing to Docker Hub. Only a pushed `v*` tag pushes changed images to Docker Hub, after smoke and `BasicSimulation` tests pass.

## Test Model

The test rules are the constitution's Principle VII; this is how each layer runs.

| Layer | What it covers | Run |
|---|---|---|
| script | hermetic bash suites with stubbed binaries: local builds, BuildKit helper, sbt warmup, SPDX headers, pull request workflow, simulation run, integration commands, Spec Kit kit, worktree hook | the `# test` line |
| image build | the last `RUN` of each Dockerfile proves its tools | `scripts/build-agent-runner.sh`, `scripts/build-agent-builder.sh`; the build workflows |
| runtime smoke | a runtime image: UID 65532, build tool, entrypoint | `tests/test_runtime_smoke.sh <image>`; the build workflows |
| integration | a pulled image of any role | `tests/test_integration.sh <image> [image-type]` |
| simulation | `BasicSimulation` of `tests/fixtures/<tool>` in a runtime image, against a server the simulation starts itself; red when it did not run or its request failed | `tests/run_gatling_simulation.sh <image> <tool>`; `.github/workflows/_build-images.yml` |

## Boundaries

**Always:** preserve backward compat for published public APIs and any downstream consumers. `*.Dockerfile` = dependency truth, `.github/workflows/` = CI/release truth.

**Ask first**, when the task or its spec does not already say so: a new or upgraded dependency, a breaking change of a published API or a serialized format, a change of how a release is built or published, a licence change; here also a renamed image or tag scheme, and a change of the environment variables, of the paths in `/home/nonroot` or of the runtime `ENTRYPOINT`. Others depend on these, and a published version cannot be taken back. With no one to answer, leave that part undone and say so in the answer.

**Never:** push images or BuildKit caches to Docker Hub from a pull request or a plain push to `main`.

## Release

The maintainer releases from `galax-io/galaxio-sdlc-backlog`. This repository has no `release-build.yml`, so `scripts/release-build.sh <milestone>` gives it no version; `scripts/release.sh docker-images [vX.Y.Z]` tags it, and the pushed tag starts `build.yml`.

What a release publishes: the changed images and tags under `galaxioteam/` on Docker Hub (not the agent builder) and a GitHub Release listing only the images published in that tag; its notes come from `mikepenz/release-changelog-builder-action` (`.github/changelog/release-changelog-builder.json`). A push to `main` cuts no release and pushes nothing to Docker Hub. Releases are single-threaded (`concurrency` group `release`, `cancel-in-progress: false`).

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

`galaxioteam/galaxio-agent-runner` (`galaxio-agent-runner.Dockerfile`) stands outside the chain (constitution, Principle VIII): the sandbox image of an agent call, built from a digest-pinned Ubuntu with `git`, `gh`, Claude Code, Codex and agy, no Java. Its CLI versions and checksums live in that file alone and move with the versions the orchestrator runs. Build it here with `scripts/build-agent-runner.sh`.

`galaxioteam/galaxio-agent-builder` (`galaxio-agent-builder.Dockerfile`) is the runner with the repositories' base toolchains (Java, Go, TypeScript, Python, shell; README lists them), each pinned and checksummed in that file, and a `java` that makes a sandbox's JVM trust the proxy, use `HOME` and listen on IPv4 (`resources/agent-java.sh`). Build it with `scripts/build-agent-builder.sh` after the runner. The release workflow does not publish it.

## Conventions

- Docker skills: `docker-syntax-dockerfile`, `docker-syntax-buildkit`, `docker-syntax-multistage`, `docker-impl-build-optimization`, `docker-impl-cicd`, `docker-errors-build`
- `# syntax=docker/dockerfile:1` at top of every Dockerfile
- `COPY --link` with `--chown=65532:65532` (numeric only — `--link` can't resolve named users like `nonroot:nonroot`)
- `RUN --mount=type=cache,target=/var/cache/apt,sharing=locked` for apt
- Warmup stage = `FROM` official tool image (`maven:`, `gradle:`, `sbtscala/`) — never `FROM debian:bookworm-slim` with JDK copied in, never `FROM base-jdk AS jdk-src` + `COPY` into the warmup
- Strip docs, man and locale in final stages; leave no JDK `src.zip`, `demo`, `man` or `jmods` in an image
- nonroot uid/gid `65532` everywhere: `--chown`, `useradd`, `USER`
- Shell scripts: `set -euo pipefail`, shellcheck-clean
- Version bumps: update Dockerfile `ARG` defaults + `.github/versions.env` (`bash .github/scripts/check-inputs.sh` verifies sync and digests)
- Required CI build-args: `JAVA_VERSION`, `BASE_VERSION`, `GALAXIO_CLI_VERSION`, `GALAXIO_CLI_CHECKSUM`, `SBT_VERSION`, `SCALA_VERSION`, `SCALA_CHECKSUM`, `GATLING_VERSION`, `GATLING_SBT_VERSION`, `PICATINNY_VERSION`, `MAVEN_VERSION`, `GRADLE_VERSION`, `BUILDER_IMAGE`, `BUILDER_VERSION`, `BUILDER_TOOL`, `RUNTIME_IMAGE`, `RUNTIME_VERSION`, `IMAGE_REVISION`, `IMAGE_CREATED`
- CI builds go through `.github/scripts/buildkit-build.sh`, not `docker build`; local builds of the agent images are `scripts/build-agent-runner.sh` and `scripts/build-agent-builder.sh`
