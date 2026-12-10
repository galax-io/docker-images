# Galaxio Docker Images

Container images published under [`galaxioteam` on Docker Hub](https://hub.docker.com/u/galaxioteam) for building and running Gatling 3.13 load tests (with sbt, Maven, or Gradle) and for running Galaxio SDLC agent sandboxes.

> [!WARNING]
> **Deprecated legacy images on Docker Hub:** Do not use `galaxioteam/gatling-runtime` or `galaxioteam/gatling-debug`. Both repositories belong to an older naming scheme, stopped receiving updates after `v0.2.10` (2026-05-24), and are unmaintained. Use the tool-specific images instead: `galaxioteam/gatling-{sbt,maven,gradle}-runtime` and `galaxioteam/gatling-{sbt,maven,gradle}-debug`.

## Contents

- [Choose an Image (Reference Matrix)](#choose-an-image)
- [Quick Start: Run Your First Gatling Simulation (Tutorial)](#quick-start-run-your-first-gatling-simulation)
- [How-to Guides](#how-to-guides)
  - [Run Gatling Simulations with sbt, Maven, or Gradle](#run-gatling-simulations-with-sbt-maven-or-gradle)
  - [Use Builder Images in CI and Multi-Stage Builds](#use-builder-images-in-ci-and-multi-stage-builds)
  - [Inspect a Failing Run with Debug Images](#inspect-a-failing-run-with-debug-images)
  - [Deploy in Kubernetes with Hardened `securityContext` and Read-Only Root Filesystem](#deploy-in-kubernetes-with-hardened-securitycontext-and-read-only-root-filesystem)
  - [Build Images Locally](#build-images-locally)
  - [Extend the Agent Runner Image](#extend-the-agent-runner-image)
- [Reference](#reference)
  - [Tagging Scheme](#tagging-scheme)
  - [Gatling Base, Builder, Runtime, and Debug Images](#gatling-base-builder-runtime-and-debug-images)
  - [Agent Sandbox Images](#agent-sandbox-images)
- [Explanation: Image Architecture and Design](#explanation-image-architecture-and-design)

---

## Choose an Image

| Image | When to use | Tags | Architecture |
|---|---|---|---|
| `galaxioteam/base-jdk` | Base image for custom Java 17/21 images that need Eclipse Temurin JDK, `galaxio`, and a non-root user (`65532`) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-builder` | CI builds and multi-stage `Dockerfile` build stages for Scala/sbt Gatling projects (includes warmed sbt/Coursier caches and `gatling-picatinny`) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-maven-builder` | CI builds and multi-stage `Dockerfile` build stages for Java/Kotlin/Scala Maven Gatling projects (includes warmed `.m2` cache) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-builder` | CI builds and multi-stage `Dockerfile` build stages for Java/Kotlin/Scala Gradle Gatling projects (includes warmed `.gradle` cache) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-runtime` | Execute Scala/sbt Gatling simulations standalone in Docker or Kubernetes | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-maven-runtime` | Execute Maven Gatling simulations standalone in Docker or Kubernetes | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-runtime` | Execute Gradle Gatling simulations standalone in Docker or Kubernetes | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-debug` | Ad-hoc troubleshooting of sbt Gatling runs (adds `curl`, `git`, `jq`, `nc`/`netcat`, `ps`) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-maven-debug` | Ad-hoc troubleshooting of Maven Gatling runs (adds `curl`, `git`, `jq`, `nc`/`netcat`, `ps`) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-debug` | Ad-hoc troubleshooting of Gradle Gatling runs (adds `curl`, `git`, `jq`, `nc`/`netcat`, `ps`) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/galaxio-agent-runner` | Sandbox base image for Galaxio SDLC agent calls (`git`, `gh`, Claude Code, Codex, `agy`) | `<version>`, `v<version>`, `<version>-amd64`, `<version>-arm64` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/galaxio-agent-builder` | Agent sandbox image with Java, Go, TypeScript, Python, and shell toolchains | Built locally (not pushed by the release workflow) | `linux/amd64`, `linux/arm64` |

See [`galaxioteam` on Docker Hub](https://hub.docker.com/u/galaxioteam) for current release versions and compressed image sizes.

---

## Quick Start: Run Your First Gatling Simulation

This walkthrough pulls the Java 21 Maven runtime image and runs a simulation from your local project directory.

### Prerequisites

- Docker installed and running (on Apple Silicon or other `arm64` hosts, pass `--platform linux/amd64` because Gatling images are `linux/amd64` only).
- A Gatling Maven project in your current directory (`pom.xml` configured with `gatling-maven-plugin` and a simulation such as `computerdatabase.BasicSimulation`).

### Steps

1. Pull a pinned release tag (replace `0.3.31` with the latest release tag from [Docker Hub](https://hub.docker.com/u/galaxioteam)):

   ```bash
   docker pull galaxioteam/gatling-maven-runtime:21-0.3.31
   ```

2. Mount your project at `/project` and run your simulation:

   ```bash
   docker run --rm \
     -v "$PWD:/project" \
     galaxioteam/gatling-maven-runtime:21-0.3.31 \
     'cd /project && mvn -B gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation'
   ```

3. Inspect the generated HTML report in `./target/gatling/` on your host machine.

> [!NOTE]
> Runtime images do **not** include a bundled simulation. Running a runtime image with no command argument only prints a usage hint and exits.

---

## How-to Guides

### Run Gatling Simulations with sbt, Maven, or Gradle

Each `gatling-<tool>-runtime` image is a thin pass-through wrapper over its matching builder image. Its `ENTRYPOINT` is `["/bin/bash", "-c"]`, so pass your full shell command as a **single quoted string** after the image reference. All Gatling images run as user `nonroot` (UID `65532`, GID `65532`), so ensure mounted output directories are writable by UID `65532`.

#### sbt (`galaxioteam/gatling-sbt-runtime`)

```bash
docker pull galaxioteam/gatling-sbt-runtime:21-0.3.31

docker run --rm \
  -v "$PWD:/project" \
  galaxioteam/gatling-sbt-runtime:21-0.3.31 \
  'cd /project && sbt "Gatling / testOnly computerdatabase.BasicSimulation"'
```

#### Maven (`galaxioteam/gatling-maven-runtime`)

```bash
docker pull galaxioteam/gatling-maven-runtime:21-0.3.31

docker run --rm \
  -v "$PWD:/project" \
  galaxioteam/gatling-maven-runtime:21-0.3.31 \
  'cd /project && mvn -B -q gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation'
```

#### Gradle (`galaxioteam/gatling-gradle-runtime`)

```bash
docker pull galaxioteam/gatling-gradle-runtime:21-0.3.31

docker run --rm \
  -v "$PWD:/project" \
  galaxioteam/gatling-gradle-runtime:21-0.3.31 \
  'cd /project && gradle --no-daemon gatlingRun -Dgatling.simulationClass=computerdatabase.BasicSimulation'
```

To use Java 17 instead of Java 21, replace the `21-` tag prefix with `17-` (for example, `17-0.3.31`).

---

### Use Builder Images in CI and Multi-Stage Builds

Builder images (`galaxioteam/gatling-{sbt,maven,gradle}-builder`) have **no custom `ENTRYPOINT`**, making them suitable as CI job containers or as base stages in custom Dockerfiles.

**Expected inputs:**
- Your Gatling project source tree (mounted or copied into the container, owned by or readable by UID `65532`).
- Optional tool flags via environment variables (`SBT_OPTS`, `GATLING_JAVA_OPTS`, `MAVEN_OPTS`, `GRADLE_OPTS`, `JAVA_OPTS_COMMON`).

**Produced outputs:**
- Compiled classes and Gatling reports in your project's build directory (`target/` for sbt and Maven; `build/` for Gradle).
- Pre-warmed dependency caches remain available under `/home/nonroot` (`.sbt` and `.cache/coursier/v1` for sbt, `.m2` for Maven, `.gradle` for Gradle).

#### Example: Bake your simulations into a project-specific runtime image

```dockerfile
FROM galaxioteam/gatling-maven-builder:21-0.3.31 AS build
WORKDIR /project
COPY --chown=65532:65532 pom.xml .
COPY --chown=65532:65532 src ./src
RUN mvn -B -DskipTests test-compile

FROM galaxioteam/gatling-maven-runtime:21-0.3.31
WORKDIR /project
COPY --from=build --chown=65532:65532 /project /project
CMD ["cd /project && mvn -B -o gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation"]
```

---

### Inspect a Failing Run with Debug Images

Use `galaxioteam/gatling-{sbt,maven,gradle}-debug` for ad-hoc troubleshooting only (not for production runs). Each debug image extends its matching runtime image with `curl`, `git`, `jq`, `nc`/`netcat`, and `ps` (`procps`) while keeping the non-root user `65532`.

```bash
docker pull galaxioteam/gatling-sbt-debug:21-0.3.31

docker run --rm -it \
  -v "$PWD:/project" \
  galaxioteam/gatling-sbt-debug:21-0.3.31 \
  'cd /project && exec /bin/bash'
```

---

### Deploy in Kubernetes with Hardened `securityContext` and Read-Only Root Filesystem

All Gatling images run as UID/GID `65532` (`nonroot`). In Kubernetes, pair the container with a restricted `securityContext` (`readOnlyRootFilesystem: true`, dropped capabilities, `allowPrivilegeEscalation: false`, `RuntimeDefault` seccomp profile) and mount writable `emptyDir` volumes for the paths your build tool writes to.

#### Writable paths for a read-only root filesystem

Each tool was verified against the repository's sample projects (`tests/fixtures/{sbt,maven,gradle}`) using `docker run --read-only --tmpfs /tmp`. Build tools write beyond `/tmp`, so mounting only `/tmp` is not enough for Gradle or sbt:

| Tool | Verified behavior with `--read-only --tmpfs /tmp` | Writable paths required |
|---|---|---|
| **All tools** | JVM writes perfdata and Gatling/Netty extracts native libraries (`netty_tcnative`) into `/tmp`; build output fails if `/project` is read-only | `/tmp` (must allow `exec` — Kubernetes `emptyDir` allows `exec` by default; Docker `--tmpfs /tmp` defaults to `noexec` and needs `--tmpfs /tmp:rw,exec`) and the project output directory |
| **Maven** | Offline compilation (`mvn -o test-compile`) succeeds with `/tmp` + writable `/project`; `gatling:test` requires `/tmp` with `exec` for Netty native libraries | `/tmp`, `/project/target` (or writable `/project`), plus a writable local repo (`-Dmaven.repo.local=/tmp/.m2` or seeded `/home/nonroot/.m2`) if resolving uncached dependencies online |
| **Gradle** | Fails immediately on startup: `Could not initialize native services. Failed to load native library 'libnative-platform.so'` because Gradle extracts native libraries and lock files into `GRADLE_USER_HOME` (`/home/nonroot/.gradle`) | `/tmp`, writable `GRADLE_USER_HOME` (with `exec`), `/project/build`, and `/project/.gradle` (or writable `/project`) |
| **sbt** | Fails immediately in launcher: `failed to create lock file /home/nonroot/.sbt/boot/sbt.boot.lock (Read-only file system)` | `/tmp`, writable `/home/nonroot/.sbt` (or redirected `sbt.boot.directory` / `sbt.global.base`), `/project/target`, and `/project/project/target` (plus writable `/home/nonroot/.cache/coursier/v1` if resolving uncached dependencies online) |

> [!IMPORTANT]
> Mounting an empty `emptyDir` directly over `/home/nonroot/.m2`, `/home/nonroot/.gradle`, `/home/nonroot/.sbt`, or `/home/nonroot/.cache` hides the pre-warmed cache baked into the image. Either copy the warmed directory into an `emptyDir` inside an `initContainer`, or point the tool's cache/boot properties at a writable directory under `/tmp` (for example, seeding `/tmp/.sbt` or `/tmp/.gradle` from `/home/nonroot`).

#### Example Kubernetes `Pod` manifest (Maven runtime)

Because `gatling-*-runtime` uses `ENTRYPOINT ["/bin/bash", "-c"]`, pass the shell command as a single item in `args`.

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: gatling-simulation
spec:
  restartPolicy: Never
  securityContext:
    runAsNonRoot: true
    runAsUser: 65532
    runAsGroup: 65532
    fsGroup: 65532
    seccompProfile:
      type: RuntimeDefault
  initContainers:
    # Optional: copy your project into the writable workspace volume,
    # and for sbt/Gradle seed the warmed cache into a writable emptyDir.
    - name: stage-project
      image: galaxioteam/gatling-maven-runtime:21-0.3.31
      args:
        - |
          cp -r /project-src/. /project/
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop:
            - ALL
      volumeMounts:
        - name: project-src
          mountPath: /project-src
          readOnly: true
        - name: project-work
          mountPath: /project
  containers:
    - name: gatling
      image: galaxioteam/gatling-maven-runtime:21-0.3.31
      args:
        - >
          cd /project &&
          mvn -B -o gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop:
            - ALL
      volumeMounts:
        - name: tmp
          mountPath: /tmp
        - name: project-work
          mountPath: /project
  volumes:
    - name: tmp
      emptyDir: {}
    - name: project-work
      emptyDir: {}
    - name: project-src
      configMap:
        name: gatling-project-files
```

For **sbt** or **Gradle**, add an `emptyDir` volume (for example `tool-cache` mounted at `/cache`), copy `/home/nonroot/.sbt` (sbt) or `/home/nonroot/.gradle` (Gradle) into `/cache` inside the `initContainer`, and mount `/cache` at `/home/nonroot/.sbt` or `/home/nonroot/.gradle` on the main container.

---

### Build Images Locally

#### Gatling image chain

Build images in dependency order, passing matching version arguments so each stage resolves your local parent image:

```bash
# 1. Base JDK image (Java 21)
docker build \
  --build-arg JAVA_VERSION=21 \
  -f java.Dockerfile \
  -t galaxioteam/base-jdk:21-local .

# 2. Builder image (pick sbt, maven, or gradle)
docker build \
  --build-arg JAVA_VERSION=21 \
  --build-arg BASE_VERSION=local \
  -f gatling-sbt-builder.Dockerfile \
  -t galaxioteam/gatling-sbt-builder:21-local .

docker build \
  --build-arg JAVA_VERSION=21 \
  --build-arg BASE_VERSION=local \
  -f gatling-maven-builder.Dockerfile \
  -t galaxioteam/gatling-maven-builder:21-local .

docker build \
  --build-arg JAVA_VERSION=21 \
  --build-arg BASE_VERSION=local \
  -f gatling-gradle-builder.Dockerfile \
  -t galaxioteam/gatling-gradle-builder:21-local .

# 3. Runtime image (change BUILDER_IMAGE and BUILDER_TOOL for maven or gradle)
docker build \
  --build-arg BUILDER_IMAGE=galaxioteam/gatling-sbt-builder \
  --build-arg BUILDER_VERSION=21-local \
  --build-arg BUILDER_TOOL=sbt \
  -f gatling-runtime.Dockerfile \
  -t galaxioteam/gatling-sbt-runtime:21-local .

# 4. Debug image (change RUNTIME_IMAGE for maven or gradle)
docker build \
  --build-arg RUNTIME_IMAGE=galaxioteam/gatling-sbt-runtime \
  --build-arg RUNTIME_VERSION=21-local \
  -f gatling-debug.Dockerfile \
  -t galaxioteam/gatling-sbt-debug:21-local .
```

To override `galaxio-cli` when building `java.Dockerfile` or `gatling-sbt-builder.Dockerfile`:

1. Open `https://github.com/galax-io/galaxio-cli/releases/tag/v<VERSION>`.
2. Download `checksums.txt` and find the SHA-256 hash for `galaxio_<VERSION>_linux_amd64.tar.gz`.
3. Pass both `GALAXIO_CLI_VERSION` and `GALAXIO_CLI_CHECKSUM`:

```bash
docker build \
  --build-arg JAVA_VERSION=21 \
  --build-arg BASE_VERSION=local \
  --build-arg GALAXIO_CLI_VERSION=0.6.1 \
  --build-arg GALAXIO_CLI_CHECKSUM=711075adfa5bd7fc188326ee4200177cfd13d997082ecc27b304e405ae035fea \
  -f gatling-sbt-builder.Dockerfile \
  -t galaxioteam/gatling-sbt-builder:21-local .
```

If `GALAXIO_CLI_CHECKSUM` does not match the downloaded archive, `sha256sum -c` fails the build before extraction.

#### Agent sandbox images

Build locally for your host architecture (nothing is pushed):

```bash
scripts/build-agent-runner.sh
scripts/build-agent-builder.sh
```

Both scripts accept an optional custom tag (defaults: `galaxioteam/galaxio-agent-runner:local` and `galaxioteam/galaxio-agent-builder:local`).

---

### Extend the Agent Runner Image

Build on `galaxioteam/galaxio-agent-runner` when your repositories need additional OS packages or tools (for example, `unzip`):

```dockerfile
FROM galaxioteam/galaxio-agent-runner:<version>
USER root
RUN apt-get update && apt-get install -y --no-install-recommends unzip && rm -rf /var/lib/apt/lists/*
USER nonroot:nonroot
```

Reference your built image in the tenant's `tenant.yaml` under `spec.sandbox.image`. Keep the pre-installed CLIs in `/usr/local/bin` at their exact versions and do not set a `WORKDIR`; the SDLC engine runs the sandbox as UID `65532` and rejects images with missing tools or mismatched CLI versions.

---

## Reference

### Tagging Scheme

#### Gatling chain (`base-jdk`, `gatling-<tool>-builder`, `gatling-<tool>-runtime`, `gatling-<tool>-debug`)

| Tag format | Example | Immutability | Source |
|---|---|---|---|
| `<java>-<version>` | `21-0.3.31`, `17-0.3.31` | Immutable | Published release (recommended for CI and production) |
| `<java>-v<version>` | `21-v0.3.31`, `17-v0.3.31` | Immutable | Published release alias |
| `<java>` | `21`, `17` | Mutable | Latest build from `main` |
| `<java>-<sha>` | `21-<40-char-commit-sha>` | Immutable | Build from `main` commit |

#### Agent runner (`galaxioteam/galaxio-agent-runner`)

| Tag format | Example | Platforms |
|---|---|---|
| `<version>`, `v<version>` | `0.3.31`, `v0.3.31` | Multi-arch manifest (`linux/amd64`, `linux/arm64`) |
| `<version>-amd64`, `<version>-arm64` | `0.3.31-amd64`, `0.3.31-arm64` | Single-architecture manifests |

---

### Gatling Base, Builder, Runtime, and Debug Images

All Gatling images share:
- Base OS: `debian:bookworm-slim`
- User & working directory: `nonroot:nonroot` (`65532:65532`), `WORKDIR /home/nonroot`
- Locale & timezone: `LANG=C.UTF-8`, `LC_ALL=C.UTF-8`, `TZ=UTC`
- Common JVM defaults: `JAVA_HOME=/opt/java/openjdk`, `JAVA_OPTS_COMMON="-Dconfig.override_with_env_vars=true -Dfile.encoding=UTF-8"`

#### `galaxioteam/base-jdk` (`java.Dockerfile`)

- **Includes:** Eclipse Temurin JDK 17 or 21 (stripped of `src.zip`, `demo`, `man`), `galaxio` CLI (`0.6.1`), `bash`, `ca-certificates`, `curl`.
- **Entrypoint / CMD:** None (default image shell).
- **Build arguments:** `JAVA_VERSION` (`21`), `GALAXIO_CLI_VERSION` (`0.6.1`), `GALAXIO_CLI_CHECKSUM`.

#### `galaxioteam/gatling-sbt-builder` (`gatling-sbt-builder.Dockerfile`)

- **Default tool versions:** sbt `1.11.3`, Gatling `3.13.5`, `gatling-sbt` `4.18.1`, `gatling-picatinny` `1.12.3`, `galaxio-cli` `0.6.1`.
- **Warmed caches:** `/home/nonroot/.sbt/`, `/home/nonroot/.cache/coursier/v1` (warmed by rendering `gatling/scala-sbt` via `galaxio template init` with Kafka, JDBC, and AMQP plugins enabled and compiling).
- **Key environment variables:** `SBT_HOME=/home/nonroot/.sbt`, `COURSIER_CACHE=/home/nonroot/.cache/coursier/v1`, `SCALA_HOME=/usr/share/scala`, `SBT_OPTS`, `GATLING_JAVA_OPTS`.
- **Build arguments:** `JAVA_VERSION` (`21`), `BASE_VERSION` (`latest`), `SBT_VERSION` (`1.11.3`), `GATLING_VERSION` (`3.13.5`), `GATLING_SBT_VERSION` (`4.18.1`), `PICATINNY_VERSION` (`1.12.3`), `GALAXIO_CLI_VERSION` (`0.6.1`), `GALAXIO_CLI_CHECKSUM`.

#### `galaxioteam/gatling-maven-builder` (`gatling-maven-builder.Dockerfile`)

- **Default tool versions:** Maven `3.9.9`, Gatling `3.13.5`, `gatling-maven-plugin` `4.16.3`.
- **Warmed cache:** `/home/nonroot/.m2/`.
- **Key environment variables:** `MAVEN_HOME=/usr/share/maven`, `MAVEN_CONFIG=/home/nonroot/.m2`, `MAVEN_OPTS="-Djava.awt.headless=true -Dfile.encoding=UTF-8"`.
- **Build arguments:** `JAVA_VERSION` (`21`), `BASE_VERSION` (`latest`), `MAVEN_VERSION` (`3.9.9`), `GATLING_VERSION` (`3.13.5`).

#### `galaxioteam/gatling-gradle-builder` (`gatling-gradle-builder.Dockerfile`)

- **Default tool versions:** Gradle `8.10.2`, Gatling `3.13.5`, `io.gatling.gradle` `3.13.5.4`.
- **Warmed cache:** `/home/nonroot/.gradle/`.
- **Key environment variables:** `GRADLE_HOME=/opt/gradle`, `GRADLE_USER_HOME=/home/nonroot/.gradle`, `GRADLE_OPTS="-Djava.awt.headless=true -Dfile.encoding=UTF-8"`.
- **Build arguments:** `JAVA_VERSION` (`21`), `BASE_VERSION` (`latest`), `GRADLE_VERSION` (`8.10.2`), `GATLING_VERSION` (`3.13.5`).

#### `galaxioteam/gatling-{sbt,maven,gradle}-runtime` (`gatling-runtime.Dockerfile`)

- **Base:** Corresponding `galaxioteam/gatling-<tool>-builder` image (inherits JDK, build tool, `galaxio`, and warmed caches).
- **Environment:** `BUILDER_TOOL` (`sbt`, `maven`, or `gradle`).
- **Entrypoint / CMD:** `ENTRYPOINT ["/bin/bash", "-c"]`; default `CMD` prints a usage hint (no bundled simulation).
- **Build arguments:** `BUILDER_IMAGE` (`galaxioteam/gatling-sbt-builder`), `BUILDER_TOOL` (`sbt`), `BUILDER_VERSION` (`latest`).

#### `galaxioteam/gatling-{sbt,maven,gradle}-debug` (`gatling-debug.Dockerfile`)

- **Base:** Corresponding `galaxioteam/gatling-<tool>-runtime` image.
- **Added tools:** `curl`, `git`, `jq`, `nc` (`netcat` symlink), `ps` (`procps`).
- **Build arguments:** `RUNTIME_IMAGE` (`galaxioteam/gatling-sbt-runtime`), `RUNTIME_VERSION` (`latest`).

---

### Agent Sandbox Images

#### `galaxioteam/galaxio-agent-runner` (`galaxio-agent-runner.Dockerfile`)

- **Base:** `nvcr.io/nvidia/base/ubuntu:24.04` pinned by digest (`linux/amd64`, `linux/arm64`).
- **User & lifecycle:** Non-root user `65532:65532`; no JDK, no build tools, no `WORKDIR`, `ENTRYPOINT`, or `CMD`.
- **Installed tools (`/usr/local/bin` and APT):** `git`, `gh`, Claude Code (`2.1.326`), Codex (`0.169.0`, with `codex-code-mode-host` and `rg`), `agy` (`1.5.20`). Every archive is verified by SHA-512 before extraction.

#### `galaxioteam/galaxio-agent-builder` (`galaxio-agent-builder.Dockerfile`)

Extends `galaxio-agent-runner` with pinned toolchains for `linux/amd64` and `linux/arm64`, all exposed in `/usr/local/bin` and checksum-verified at build time:

| Language / Area | Tools and pinned versions |
|---|---|
| Java, Scala, Kotlin | Temurin JDK 25, sbt `1.13.1`, Maven `3.9.16`, Gradle `9.9.3` |
| Go | Go `1.27.4`, `golangci-lint` `2.15.0` |
| TypeScript, JavaScript | Node.js `26.13.1` (with `npm`/`npx`), TypeScript `7.0.2`, `bun` `1.4.5` |
| Python | `uv` `0.13.10`, Python `3.15.2`, `ruff` `0.17.6` |
| Shell | `shellcheck` `0.11.0`, `shfmt` `3.14.1` |
| Native & archive utilities | `build-essential` (`gcc`, `make`), `curl`, `jq`, `unzip`, `zip`, `xz` (`xz-utils`) |

- **`java` wrapper (`/usr/local/bin/java`):** Inside an OpenShell sandbox (when the proxy CA certificate is present), the wrapper builds a temporary copy of the JDK trust store containing the proxy CA and injects `JDK_JAVA_OPTIONS` with `-Djavax.net.ssl.trustStore`, `-Duser.home="$HOME"`, and `-Djava.net.preferIPv4Stack=true` so package downloads and local servers (including the Gradle daemon) work cleanly. Outside OpenShell, it runs the JDK directly.
- **Package registries:** The sandbox opens no external registries by default. Declare required hosts in `spec.sandbox.packages`:

| Ecosystem | Hosts |
|---|---|
| sbt | `repo1.maven.org` |
| Maven, Gradle | `repo.maven.apache.org`; Gradle plugins and wrapper: `plugins.gradle.org`, `plugins-artifacts.gradle.org`, `services.gradle.org` |
| TypeScript, JavaScript | `registry.npmjs.org` |
| Go | `proxy.golang.org`, `sum.golang.org` |
| Python | `pypi.org`, `files.pythonhosted.org` |

A repository that needs a different JDK or extra tools should build a dedicated image on top of `galaxioteam/galaxio-agent-runner`.

---

## Explanation: Image Architecture and Design

### Image Inheritance Hierarchy

The repository maintains two independent image trees:

```text
java.Dockerfile  (galaxioteam/base-jdk — debian:bookworm-slim + Eclipse Temurin JDK + galaxio)
└── gatling-{sbt,maven,gradle}-builder.Dockerfile  (galaxioteam/gatling-{sbt,maven,gradle}-builder)
    └── gatling-runtime.Dockerfile                 (galaxioteam/gatling-{sbt,maven,gradle}-runtime)
        └── gatling-debug.Dockerfile               (galaxioteam/gatling-{sbt,maven,gradle}-debug)

galaxio-agent-runner.Dockerfile  (galaxioteam/galaxio-agent-runner — Ubuntu 24.04, amd64 + arm64)
└── galaxio-agent-builder.Dockerfile  (galaxioteam/galaxio-agent-builder — local build)
```

### Why the Gatling Chain Uses Debian `bookworm-slim` and Tool-Specific Images

- **Shell and POSIX utilities:** The `sbt`, `mvn`, and `gradle` launcher scripts rely on `/bin/bash` and standard GNU/POSIX utilities (`uname`, `dirname`, `basename`). Using `debian:bookworm-slim` provides that runtime environment without carrying a full Ubuntu userspace or package manager cache.
- **One chain per build tool:** Splitting `sbt`, `maven`, and `gradle` into separate builder, runtime, and debug images keeps each image's warmed dependency cache focused on a single ecosystem rather than shipping all three build tools and caches in one oversized image.
- **Thin runtime wrapper:** `gatling-runtime.Dockerfile` intentionally adds only `BUILDER_TOOL` and `ENTRYPOINT ["/bin/bash", "-c"]` on top of its builder image. This preserves the warmed offline caches and non-root ownership (`65532:65532`) while giving standalone Docker and Kubernetes runs a uniform command interface.
- **Relationship to `galaxio-cli`:** `galaxioteam/galaxio` (from [galax-io/galaxio-cli](https://github.com/galax-io/galaxio-cli)) is not a parent image of any image in this repository. Instead, `java.Dockerfile` downloads and SHA-256-verifies the `galaxio` binary directly into `galaxioteam/base-jdk`.
