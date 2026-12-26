# docker-images Constitution

## Core Principles

### I. The image chain is the contract

- Every Gatling image MUST be built `FROM` its parent in the chain `base-jdk` -> `gatling-<tool>-builder`
  -> `gatling-<tool>-runtime` -> `gatling-<tool>-debug`, for `<tool>` in `sbt`, `maven`, `gradle`,
  as drawn in `AGENTS.md` ("Image Hierarchy"). The parent is chosen by the build arguments
  `BASE_VERSION`, `BUILDER_IMAGE`/`BUILDER_VERSION` and `RUNTIME_IMAGE`/`RUNTIME_VERSION`.
- A change MUST NOT skip a link, rename an image under `galaxioteam/`, or drop a tool or a Java line
  of the CI matrix (`java-version: ['17', '21']`, `tool: ['sbt', 'maven', 'gradle']` in
  `.github/workflows/_build-images.yml`, called by `build.yml` and `pull-request-build.yml`) without
  a deliberate, announced breaking change (Principle VI).
- The root of the chain is `java.Dockerfile`, built `FROM debian:bookworm-slim`; `galaxioteam/galaxio`
  is not a base of the images that run tests.
- One Dockerfile per role: `java.Dockerfile`, `gatling-builder.Dockerfile`,
  `gatling-runtime.Dockerfile` and `gatling-debug.Dockerfile`; builder, runtime and debug stay
  parameterized over the tool or parent, not copied per tool.

Rationale: downstream users and CI pull images by name and tag; each layer relies on what its parent
installed (the JDK, `galaxio`, the build tool, the warmed caches).

### II. Non-root UID 65532 in every image

- The final stage of every image MUST end with `USER nonroot:nonroot`, where `nonroot` is UID/GID
  `65532`, created once in `java.Dockerfile`.
- Every `COPY --link` with `--chown` MUST use the numeric `--chown=65532:65532` (user-owned files
  and warmed caches); a named user with `--link` MUST NOT be used (system binaries stay root-owned
  without `--chown`).
- A stage MAY switch to `USER root` only to install files and MUST switch back in the same stage.

Rationale: `tests/test_runtime_smoke.sh` and `tests/test_integration.sh` assert UID `65532`; the README
tells users to run with dropped capabilities and no privilege escalation.

### III. Pinned and verified inputs, versions in one step

- Every binary fetched over the network during a build or a CI job MUST be checked against a SHA-256
  before use: `galaxio-cli` with `GALAXIO_CLI_CHECKSUM` and `sha256sum -c` (`java.Dockerfile`,
  `gatling-builder.Dockerfile`), BuildKit with `BUILDKIT_CHECKSUM` and `BUILDKIT_CHECKSUM_ARM64`
  in `.github/versions.env`.
  Bumping a version MUST bump its checksum in the same change.
- Tool versions (`GATLING_VERSION`, `GATLING_SBT_VERSION`, `SBT_VERSION`, `PICATINNY_VERSION`,
  `GALAXIO_CLI_VERSION`, `MAVEN_VERSION`, `GRADLE_VERSION`) MUST change together in the Dockerfile
  `ARG` defaults and `.github/versions.env`; a version
  present in only some of these places is a violation.
- Upstream base images MUST be named with an explicit version tag. `latest` MUST NOT be used as a
  parent at all, neither for an external image nor in this repository's own chain: a chain argument
  (`BASE_VERSION`, `BUILDER_VERSION`, `RUNTIME_VERSION`) has no default of `latest`, and a build
  without an explicit version fails.

Rationale: a silent upstream change or a half-applied bump produces images that differ between PR
and release builds.

### IV. Lean multi-stage builds through BuildKit

- Every Dockerfile MUST start with `# syntax=docker/dockerfile:1`.
- A warmup stage MUST be `FROM` the official tool image (`maven:`, `gradle:`, `sbtscala/scala-sbt`);
  it MUST NOT be assembled from `debian:bookworm-slim` with a JDK copied in.
- The final stage MUST copy only the artifacts it needs (`COPY --from=...`); JDK `src.zip`, `demo`,
  `man`, `jmods`, and `/usr/share/{doc,man,info,locale}` stay out of final images.
- apt in a build MUST use `RUN --mount=type=cache,target=/var/cache/apt,sharing=locked`.
- CI images MUST be built through `.github/scripts/buildkit-build.sh` (registry cache in
  `ghcr.io/galax-io/docker-images-cache`), not `docker build`.

Rationale: the size and attack surface of the published images are the point of this repository.

### V. Warmed caches are the product

- Each builder MUST resolve and compile a Gatling project at build time so its cache (`~/.sbt` and
  Coursier, `~/.m2`, `~/.gradle`) lands in `/home/nonroot`, owned by `65532`.
- The sbt builder MUST warm through `galaxio template init gatling/scala-sbt`
  (`resources/sbt-warmup.sh`) with the Kafka, JDBC and AMQP plugins and Picatinny enabled, so the
  cache matches what users generate with `galaxio-cli`.
- Every image MUST end with a `RUN` that proves its tools work (`java --version`, the build tool's
  `--version`, `galaxio version`); a build that cannot run them fails.

Rationale: containers built from these images must not re-download dependencies at run time.

### VI. Published tags are never overwritten

- Registry limits are a budget. Docker Hub pull and push limits are shared by every build, and a
  storm of pushes and pulls during active development exhausts them. Neither pull request builds nor
  plain pushes to `main` push images or caches to Docker Hub. The Gatling chain is built and tested
  locally via OCI layout and local Docker load before any push, and BuildKit cache lives in GHCR.
- Version tags (`<java>-<X.Y.Z>`, `<java>-v<X.Y.Z>`) are produced only by `build.yml` on a pushed `v*` tag,
  whose version `scripts/release.sh` of the backlog chooses; `build.yml` computes no version, creates
  no tag and has no manual dispatch. A plain push to `main` MUST NOT cut a release. Only images whose
  inputs changed since the previous `v*` tag are rebuilt and pushed, and the GitHub Release lists only
  those published images.
- Releases are single-threaded (`concurrency: group: release`, `cancel-in-progress: false`).
- A change that renames or removes an image, a tag scheme, an environment variable, a
  path in `/home/nonroot`, or the runtime `ENTRYPOINT` MUST be marked breaking.

Rationale: users pin `galaxioteam/*:<java>-<version>`; the release text in `build.yml` lists those
tags for every image.

### VII. Deterministic gates before merge (NON-NEGOTIABLE)

Every behavior change in repository scripts, workflows, or image builds is driven by a test or deterministic gate that failed first.

- Every behavior change is driven by a test that failed first, run via the verified commands in `.specify/memory/tdd-profile.md`: a test exists and has been observed failing, for the right reason, before the code that makes it pass; failure output is recorded in `specs/<feature>/tdd/cycle-log.md`.
- Test tasks are not optional: `tasks.md` places each behavior's test task before its implementation task, and the implementation task is not started until the test is red.
- Tests are never weakened, skipped, deleted, or filtered out to reach green. When a test and the code disagree, `spec.md` decides which is wrong.
- Every acceptance criterion in `spec.md` has at least one acceptance test that exercises the real entry point.
- Refactoring happens only on a green suite while keeping behavior tests intact.
- Test strength is verified, not assumed: mutation testing on the changed files where a mutation tool exists, and a deliberate-mutant spot check where it does not.
- A change to a shell script MUST pass ShellCheck (`.github/workflows/shellcheck.yml`, severity
  warning) and keep `set -euo pipefail` (or `set -eu` for POSIX `sh`).
- A change to a Dockerfile MUST pass `hadolint *.Dockerfile` before commit (`AGENTS.md`).
- A change to `.github/scripts/buildkit-build.sh` or `resources/sbt-warmup.sh` MUST come with a
  failing-then-passing case in `tests/test_buildkit_build.sh` or `tests/test_sbt_warmup.sh`.
- Every runtime image MUST pass `tests/test_runtime_smoke.sh` and the `BasicSimulation` run against
  `tests/fixtures/<tool>` in CI before it ships.
- Every built image variant (`base-jdk`, `builder`, `runtime`, `debug`)
  MUST pass non-root UID `65532` verification, compressed size and layer budget checks
  (`.github/scripts/verify-image.sh` against `.github/image-budgets.env`), and pre-push Trivy
  `CRITICAL,HIGH` CVE scanning (`.github/actions/scan-image`) in CI.
- Refactoring MUST NOT change a test in the same commit as a behavior change.
- **Documentation-only comments:** Code comments MUST be used strictly for documentation attached to packages or declarations (public API docs, docstrings, generated or contract documentation) and mandatory tool directives (`// Deprecated:`, `//nolint:` with reason, `//go:`, `# shellcheck disable=`, action SHA version pins, or compiler-warning suppressions). Explanatory comments inside function, method, or test bodies — whether explaining what or why, or excusing hacks, workarounds, or unclear code — are FORBIDDEN: fix the underlying code or design so it is self-explanatory. Where code you change holds such a comment, remove it and rework the code it excuses.

Rationale: these images are only checked by running them; a red chain is never released.

### VIII. Public contracts and dependencies

- **Uses `galaxio-cli`** (API): the `galaxio` binary is installed from the `galax-io/galaxio-cli`
  release tarball `galaxio_<version>_linux_amd64.tar.gz`; the images rely on `galaxio version`,
  `galaxio template configure` and `galaxio template init`. A change of the CLI's command surface
  or release asset name is a breaking input here.
- **Uses `galaxio-template-registry`** (template): the sbt warmup renders `gatling/scala-sbt`, fetched
  from `galax-io/templates-gatling` with the values in `resources/sbt-warmup.sh`. Template values the
  warmup passes MUST stay valid for the ref it pins.
- **Offers**: the images under `galaxioteam/` on Docker Hub, their tags, `HOME=/home/nonroot`,
  the build tool environment variables (`SBT_OPTS`, `COURSIER_CACHE`, `MAVEN_CONFIG`,
  `GRADLE_USER_HOME`, `GATLING_JAVA_OPTS`, `JAVA_OPTS_COMMON`) and the runtime `ENTRYPOINT
  ["/bin/bash", "-c"]`. These are public; changing them follows Principle VI.
- `catalog-info.yaml` relations MUST be updated in the same change that adds or removes a
  dependency.

Rationale: what the images take from other repositories and what users take from the
images break silently when one side changes alone.

### IX. Secrets and least privilege

- Docker Hub credentials exist only as the repository or `production` environment secrets
  `DOCKER_USERNAME` and `DOCKER_PASSWORD`; no credential, token or registry password is committed or
  baked into an image layer.
- Only dedicated `publish-*` release jobs attach `environment: production` and log into Docker Hub
  (via `secrets: inherit` in `build.yml` only; `pull-request-build.yml` passes no Docker Hub secrets
  and never uses `secrets: inherit`).
- Every job MUST declare minimal `permissions:`; `pull-request-build.yml` grants only `contents: read`,
  `packages: read` for GHCR cache pulls, and `security-events: write` for Trivy SARIF upload.
  `build.yml` grants `packages: write` for GHCR cache export, `security-events: write` for Trivy SARIF
  upload, and `id-token: write` / `attestations: write` for keyless `cosign` signing, SBOM, and SLSA
  provenance attestations; only `github-release` (the GitHub Release) in `build.yml` writes `contents`.

Rationale: a secret in a published layer or a wider token in a job reaches everyone who can read the
image or change the workflow.

## Governance

- This constitution supersedes every other practice document in the repository; `AGENTS.md`
  MUST agree with it, and where the two conflict this document wins.
- It is changed by a pull request that the maintainer merges.
- Versioning: MAJOR — a principle is removed or redefined incompatibly; MINOR — a principle is
  added or materially expanded; PATCH — wording with no change of meaning.
- A plan's Constitution Check names only the principles the change touches.
- An exception to a principle is recorded in the plan's Complexity Tracking with an owner and a
  removal date; an exception without both is a violation.

**Version**: 6.2.0 | **Ratified**: 2026-10-20 | **Last Amended**: 2026-12-26
