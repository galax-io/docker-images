# docker-images

Production-oriented container images for the Galaxio team.

## Images

Every Gatling image here is built on `debian:bookworm-slim`, through this chain (the [agent runner](#galaxio-agent-runnerdockerfile) stands apart):

```text
java.Dockerfile  (galaxioteam/base-jdk, debian:bookworm-slim + JDK)
└── gatling-{sbt,maven,gradle}-builder.Dockerfile
    └── gatling-runtime.Dockerfile
        └── gatling-debug.Dockerfile
```

This repo does not build a distroless or other minimal-userspace base image.
`galaxioteam/galaxio`, the image of
[galax-io/galaxio-cli](https://github.com/galax-io/galaxio-cli), is not a
parent of any image here.

### `java.Dockerfile`

Hardened Java 21 JDK image:

- `debian:bookworm-slim` with `bash`, `ca-certificates` and `curl` added
- full JDK copied from Eclipse Temurin
- non-root by default
- UTF-8 defaults baked in

Build:

```bash
docker build -f java.Dockerfile -t galaxioteam/java:local .
```

### `gatling-sbt-builder.Dockerfile`

Builder image for Scala Gatling projects:

- warms the caches in a `sbtscala/scala-sbt` stage; the final image is `galaxioteam/base-jdk` (Debian bookworm-slim)
- warms `sbt` and Coursier caches
- installs `galaxio-cli`
- warms dependencies by rendering `gatling/scala-sbt` from the Galaxio template registry
- keeps `gatling-picatinny` in the generated warmup project
- keeps shell tooling because it is a CI/builder image, not a production runtime

Build:

```bash
docker build -f gatling-sbt-builder.Dockerfile -t galaxioteam/gatling-sbt-builder:local .
```

#### Build arguments

| Argument | Default | Description |
|---|---|---|
| `GALAXIO_CLI_VERSION` | `0.6.1` | Version of `galaxio-cli` to download. |
| `GALAXIO_CLI_CHECKSUM` | _(see Dockerfile)_ | SHA256 checksum of the `galaxio-cli` release tarball. Used to verify the download before extraction. |

**`GALAXIO_CLI_CHECKSUM`** — how to find and use it:

1. Open the release page for the target version:
   `https://github.com/galax-io/galaxio-cli/releases/tag/v<VERSION>`
2. Download `checksums.txt` from the release assets and locate the line for
   `galaxio_<VERSION>_linux_amd64.tar.gz`.
3. Pass the hash at build time:

```bash
docker build \
  --build-arg GALAXIO_CLI_VERSION=0.6.1 \
  --build-arg GALAXIO_CLI_CHECKSUM=711075adfa5bd7fc188326ee4200177cfd13d997082ecc27b304e405ae035fea \
  -f gatling-sbt-builder.Dockerfile \
  -t galaxioteam/gatling-sbt-builder:local .
```

If `GALAXIO_CLI_CHECKSUM` does not match the downloaded file, the build will
fail at the `sha256sum -c` step before any binary is extracted.

### `gatling-maven-builder.Dockerfile`

Builder image for Gatling Maven projects:

- warms the caches in an official Maven + Temurin stage; the final image is `galaxioteam/base-jdk` (Debian bookworm-slim)
- warms the local `.m2` repository with Gatling 3.13 dependencies
- intended for Java/Kotlin/Scala Maven projects

Build:

```bash
docker build -f gatling-maven-builder.Dockerfile -t galaxioteam/gatling-maven-builder:local .
```

### `gatling-gradle-builder.Dockerfile`

Builder image for Gatling Gradle projects:

- warms the caches in an official Gradle + JDK 21 stage; the final image is `galaxioteam/base-jdk` (Debian bookworm-slim)
- warms the Gradle cache with Gatling 3.13 dependencies
- intended for Java/Kotlin/Scala Gradle projects

Build:

```bash
docker build -f gatling-gradle-builder.Dockerfile -t galaxioteam/gatling-gradle-builder:local .
```

### `gatling-runtime.Dockerfile`

Gatling 3.13 runtime image, built on top of a builder image (`BUILDER_IMAGE`, `gatling-sbt-builder` by default). Its base is therefore Debian (`debian:bookworm-slim`, through `galaxioteam/base-jdk`):

- not distroless: it keeps `bash` and starts through `/bin/bash -c`
- non-root user, inherited from the builder image
- offline Maven cache warmed at build time

Why not distroless?

Gatling `3.13.x` ships as a Maven-wrapper-based bundle. Running the official bundle requires a shell and a few POSIX utilities because `mvnw` is a shell script. The runtime image therefore keeps the Debian userspace of its builder image.

Build runtime:

```bash
docker build -f gatling-runtime.Dockerfile -t galaxioteam/gatling-runtime:local .
```

### `gatling-debug.Dockerfile`

Debug-friendly Gatling 3.13 image:

- shell, git, jq, curl, netcat, procps
- meant only for troubleshooting and ad-hoc inspection

Build:

```bash
docker build -f gatling-debug.Dockerfile -t galaxioteam/gatling-debug:local .
```

Run bundled sample simulation:

```bash
docker run --rm galaxioteam/gatling-runtime:local
```

Override the Maven/Gatling goal:

```bash
docker run --rm galaxioteam/gatling-runtime:local test gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation
```

### `galaxio-agent-runner.Dockerfile`

`galaxioteam/galaxio-agent-runner`: the sandbox image of an agent call in the Galaxio SDLC. Ubuntu 24.04 pinned by digest, for `linux/amd64` and `linux/arm64`:

- `git`, `gh`
- Claude Code, Codex and agy at the versions the SDLC engine runs, in `/usr/local/bin`, with Codex's code-mode host and `ripgrep`
- non-root user `65532`; no JDK, no build tool, no `WORKDIR`, `ENTRYPOINT` or `CMD`

Build it on this machine (nothing is pushed), as `galaxioteam/galaxio-agent-runner:local` or the tag you give:

```bash
scripts/build-agent-runner.sh
```

#### Your own runner

Build on it to give the agents your tools, here `unzip`:

```dockerfile
FROM galaxioteam/galaxio-agent-runner:<version>
USER root
RUN apt-get update && apt-get install -y --no-install-recommends unzip && rm -rf /var/lib/apt/lists/*
USER nonroot:nonroot
```

Name the built image in the tenant's `tenant.yaml`, as `spec.sandbox.image`. Keep the tools above where they are and set no `WORKDIR`; the engine runs the sandbox as user `65532` and stops a call whose image lacks a tool or has another version of a CLI.

### `galaxio-agent-builder.Dockerfile`

`galaxioteam/galaxio-agent-builder`: the agent runner with the base toolchains of the Galaxio SDLC's repositories, for the same platforms, every tool in `/usr/local/bin`:

| For | Tools |
|---|---|
| Java, Scala, Kotlin | Temurin JDK 25, sbt 1.13.1, Maven 3.9.16, Gradle 9.9.3 |
| Go | Go 1.27.4, golangci-lint 2.15.0 |
| TypeScript, JavaScript | Node.js 26.13.1 LTS (with npm), TypeScript 7.0.2, bun 1.4.5 |
| Python | uv 0.13.10, Python 3.15.2, ruff 0.17.6 |
| Shell | shellcheck 0.11.0, shfmt 3.14.1 |
| Builds | `build-essential` (gcc, make), `curl`, `jq`, `unzip`, `zip`, `xz` |

- each version is pinned and each archive checked by its publisher's checksum before it is opened (TypeScript through bun's registry integrity, Python through uv's); the build fails unless every tool runs at its version
- `java` is a wrapper: in a sandbox of OpenShell it gives the JVM a copy of the JDK's trust store with the proxy's authority, `HOME` as its home and the IPv4 stack, through `JDK_JAVA_OPTIONS`, so that packages download and local servers, Gradle's daemon among them, start; elsewhere it runs the JDK as it is

The sandbox opens no registry by itself: a tenant lists the ones its repositories use as `spec.sandbox.packages`, usually

| For | Hosts |
|---|---|
| sbt | `repo1.maven.org` |
| Maven, Gradle | `repo.maven.apache.org`; Gradle plugins and wrapper `plugins.gradle.org`, `plugins-artifacts.gradle.org`, `services.gradle.org` |
| TypeScript, JavaScript | `registry.npmjs.org` |
| Go | `proxy.golang.org`, `sum.golang.org` |
| Python | `pypi.org`, `files.pythonhosted.org` |

Build it on this machine (nothing is pushed), on the runner built there:

```bash
scripts/build-agent-runner.sh
```

```bash
scripts/build-agent-builder.sh
```

A tenant names it as `spec.sandbox.image`. A repository that needs another JDK, or another tool, takes an image of its own on the runner.

## Production guidance

For production and CI usage, prefer the following split:

1. Use `gatling-sbt-builder`, `gatling-maven-builder`, and `gatling-gradle-builder` only as builder images.
2. Use `gatling-runtime` as the smallest safe image when you need the official 3.13 bundle workflow.
3. Use `gatling-debug` only for troubleshooting.
4. Run containers with:
   - read-only root filesystem
   - dropped Linux capabilities
   - `allowPrivilegeEscalation=false`
   - `seccomp=RuntimeDefault`
5. Pin upstream base images by digest in CI/CD before publishing to production registries.

## Main improvements versus the previous setup

- removed `apt-get upgrade` from image builds
- stopped copying a near-complete Ubuntu userspace into the base image
- made the base image truly minimal
- made Java runtime images non-root by default
- split Gatling images by builder tool: `sbt`, `maven`, `gradle`
- separated production and debug concerns
- switched sbt warmup from `g8` to `galaxio-cli`
- updated Picatinny in sbt warmup to the latest verified version
- fixed `SBT_OPTS` handling in the sbt builder

Docker Hub: [galaxioteam](https://hub.docker.com/u/galaxioteam)


<!-- IMAGE-SIZES-START -->

_Image sizes are not currently published here. The versioned image tags this
table would query were never actually pushed to Docker Hub, a symptom of the
release-tagging bug fixed in [#129](https://github.com/galax-io/docker-images/pull/129)
— see [#132](https://github.com/galax-io/docker-images/issues/132) for
details. Sizes are no longer generated into this README; see
[Docker Hub](https://hub.docker.com/u/galaxioteam) for current image tags and
their sizes._

<!-- IMAGE-SIZES-END -->
