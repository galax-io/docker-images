# docker-images

Container images published on [Docker Hub (`galaxioteam`)](https://hub.docker.com/u/galaxioteam) for building and running Gatling 3.13 load tests with sbt, Maven, and Gradle on Java 17 and Java 21, plus multi-architecture sandbox images for Galaxio SDLC agents.

> [!WARNING]
> **Deprecated Docker Hub repositories:** `galaxioteam/gatling-runtime` and `galaxioteam/gatling-debug` (last pushed 2026-05-24, `v0.2.10`) use an older naming scheme and are no longer updated. Use the tool-specific images instead: `galaxioteam/gatling-{sbt,maven,gradle}-runtime` and `galaxioteam/gatling-{sbt,maven,gradle}-debug`.
>
> `galaxioteam/java` is not published on Docker Hub. Use `galaxioteam/base-jdk`.

## Image Catalog

Choose an image by build tool and role:

| Image | When to use | Tags | Architecture |
|---|---|---|---|
| `galaxioteam/base-jdk` | Minimal Debian + Eclipse Temurin JDK (`17` or `21`) and `galaxio-cli` base for custom Java images | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-builder` | CI builds and multi-stage Dockerfiles for Scala/sbt Gatling projects (warmed sbt & Coursier caches, no custom `ENTRYPOINT`) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-maven-builder` | CI builds and multi-stage Dockerfiles for Maven Gatling projects (warmed `.m2` repository, no custom `ENTRYPOINT`) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-builder` | CI builds and multi-stage Dockerfiles for Gradle Gatling projects (warmed `.gradle` cache, no custom `ENTRYPOINT`) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-runtime` | Running Scala/sbt Gatling simulations standalone or in Kubernetes (`ENTRYPOINT ["/bin/bash", "-c"]`) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-maven-runtime` | Running Maven Gatling simulations standalone or in Kubernetes (`ENTRYPOINT ["/bin/bash", "-c"]`) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-runtime` | Running Gradle Gatling simulations standalone or in Kubernetes (`ENTRYPOINT ["/bin/bash", "-c"]`) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-debug` | Ad-hoc inspection of sbt Gatling runs (`curl`, `git`, `jq`, `nc`, `ps` added on top of runtime) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-maven-debug` | Ad-hoc inspection of Maven Gatling runs (`curl`, `git`, `jq`, `nc`, `ps` added on top of runtime) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-debug` | Ad-hoc inspection of Gradle Gatling runs (`curl`, `git`, `jq`, `nc`, `ps` added on top of runtime) | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/galaxio-agent-runner` | Sandbox base for Galaxio SDLC agent calls (`git`, `gh`, Claude Code, Codex, `agy`; no JDK) | `<version>`, `v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/galaxio-agent-builder` | Agent runner with polyglot build toolchains (built locally via `scripts/build-agent-builder.sh`; not pushed by release CI) | Local build (`:local`) | `linux/amd64`, `linux/arm64` |

### Tagging Conventions

No `:latest` tag is published for JDK or Gatling images. Always specify a Java major version (`17` or `21`), and pin a release tag or digest in CI and production:

| Tag pattern | Example | Stability | Published on |
|---|---|---|---|
| `<java>-<version>` / `<java>-v<version>` | `21-0.3.31`, `21-v0.3.31` | Immutable release (recommended) | Tagged releases |
| `<java>` | `17`, `21` | Mutable (`main` HEAD) | Push to `main` |
| `<java>-<sha>` | `21-<40-char-git-sha>` | Immutable commit snapshot | Push to `main` |
| `<version>` / `v<version>` | `0.3.31`, `v0.3.31` | Multi-arch release manifest (`galaxio-agent-runner`) | Tagged releases |

### Image Hierarchy

All Gatling images are built on `debian:bookworm-slim` through the following chain (the [agent sandbox images](#agent-sandbox-images) use Ubuntu 24.04 and stand apart):

```text
galaxioteam/base-jdk                       (java.Dockerfile)
└── galaxioteam/gatling-<tool>-builder     (gatling-{sbt,maven,gradle}-builder.Dockerfile)
    └── galaxioteam/gatling-<tool>-runtime (gatling-runtime.Dockerfile)
        └── galaxioteam/gatling-<tool>-debug (gatling-debug.Dockerfile)
```

All images run as non-root user `nonroot` (`UID=65532`, `GID=65532`). JDK and Gatling images default to `WORKDIR /home/nonroot`, `LANG=C.UTF-8`, `LC_ALL=C.UTF-8`, and `TZ=UTC`.

## Quickstart

Runtime images do **not** include a bundled sample simulation; running one with no arguments only prints a usage hint. Mount your Gatling project into the container and pass the simulation command as a single shell string (runtime images set `ENTRYPOINT ["/bin/bash", "-c"]`).

Because containers run as non-root `UID 65532`, ensure the project directory (or mounted `target/` / `build/` output directories) is writable by `65532:65532` on Linux hosts.

### sbt (Scala)

```bash
docker pull galaxioteam/gatling-sbt-runtime:21

docker run --rm \
  -v "$PWD:/project" \
  galaxioteam/gatling-sbt-runtime:21 \
  'cd /project && sbt "Gatling / testOnly computerdatabase.BasicSimulation"'
```

Gatling HTML reports are written to `target/gatling/`.

### Maven

```bash
docker pull galaxioteam/gatling-maven-runtime:21

docker run --rm \
  -v "$PWD:/project" \
  galaxioteam/gatling-maven-runtime:21 \
  'cd /project && mvn -q gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation'
```

Gatling HTML reports are written to `target/gatling/`.

### Gradle

```bash
docker pull galaxioteam/gatling-gradle-runtime:21

docker run --rm \
  -v "$PWD:/project" \
  galaxioteam/gatling-gradle-runtime:21 \
  'cd /project && gradle --no-daemon gatlingRun -Dgatling.simulationClass=computerdatabase.BasicSimulation'
```

Gatling HTML reports are written to `build/reports/gatling/`.

> Replace `:21` with `:17` for Java 17, or pin a release tag such as `:21-0.3.31` for reproducible runs.

## Using the Gatling Images

### Runtime Images (`gatling-{sbt,maven,gradle}-runtime`)

Each `galaxioteam/gatling-<tool>-runtime` image is a thin pass-through wrapper built directly `FROM galaxioteam/gatling-<tool>-builder`. It inherits the JDK, build tool, `galaxio-cli`, non-root user (`65532:65532`), and warmed dependency caches, and adds:

- `ENV BUILDER_TOOL=<sbt|maven|gradle>`
- `ENTRYPOINT ["/bin/bash", "-c"]`
- Default `CMD` printing a usage hint (no bundled simulation)

#### Packaging a self-contained simulation image

For repeatable execution in CI or Kubernetes without mounting source files at runtime, build a downstream image on top of a pinned runtime tag:

```dockerfile
FROM galaxioteam/gatling-maven-runtime:21-0.3.31

WORKDIR /project
COPY --chown=65532:65532 pom.xml .
COPY --chown=65532:65532 src ./src

# Pre-compile test classes into the image
RUN mvn -q -DskipTests test-compile

CMD ["mvn -q gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation"]
```

Run the packaged image and collect reports on the host:

```bash
docker build -t my-load-tests:local .
docker run --rm -v "$PWD/reports:/project/target/gatling" my-load-tests:local
```

Override the simulation at runtime by passing a single command string:

```bash
docker run --rm my-load-tests:local \
  'mvn -q gatling:test -Dgatling.simulationClass=computerdatabase.OtherSimulation'
```

### Builder Images (`gatling-{sbt,maven,gradle}-builder`)

Builder images have no custom `ENTRYPOINT`, making them directly usable as CI job containers and multi-stage build bases.

#### Inputs, outputs, and pre-warmed caches

| Image | Pinned tools & warmed dependencies | Warmed cache path | Expected input | Primary output |
|---|---|---|---|---|
| `galaxioteam/gatling-sbt-builder` | sbt `1.11.3`, Scala `2.13.16`, `galaxio-cli` `0.6.1`; warmed with Gatling `3.13.5`, `gatling-sbt` `4.18.1`, `gatling-picatinny` `1.12.3` (Kafka, JDBC, AMQP plugins enabled) | `/home/nonroot/.sbt/`, `/home/nonroot/.cache/coursier/v1` | sbt project (`build.sbt`, `project/`, `src/`) | Compiled artifacts in `target/`, Gatling reports in `target/gatling/` |
| `galaxioteam/gatling-maven-builder` | Apache Maven `3.9.9`, `galaxio-cli` `0.6.1`; warmed with Gatling `3.13.5`, `gatling-maven-plugin` `4.16.3` | `/home/nonroot/.m2/` | Maven project (`pom.xml`, `src/`) | Compiled artifacts in `target/`, Gatling reports in `target/gatling/` |
| `galaxioteam/gatling-gradle-builder` | Gradle `8.10.2`, `galaxio-cli` `0.6.1`; warmed with Gatling `3.13.5`, `io.gatling.gradle` `3.13.5.4` | `/home/nonroot/.gradle/` | Gradle project (`build.gradle`, `settings.gradle`, `src/`) | Compiled artifacts in `build/`, Gatling reports in `build/reports/gatling/` |

Example using a builder image directly in CI (no `bash -c` wrapper):

```bash
docker run --rm \
  -v "$PWD:/project" \
  -w /project \
  galaxioteam/gatling-maven-builder:21 \
  mvn -q -DskipTests test-compile
```

#### Preconfigured environment variables

| Image | Environment variables |
|---|---|
| `base-jdk` (inherited by all Gatling images) | `JAVA_HOME=/opt/java/openjdk`, `JAVA_OPTS_COMMON="-Dconfig.override_with_env_vars=true -Dfile.encoding=UTF-8"`, `LANG=C.UTF-8`, `LC_ALL=C.UTF-8`, `TZ=UTC` |
| `gatling-sbt-builder` / `-runtime` / `-debug` | `HOME=/home/nonroot`, `SBT_HOME=/home/nonroot/.sbt`, `COURSIER_CACHE=/home/nonroot/.cache/coursier/v1`, `SCALA_HOME=/usr/share/scala`, `SBT_OPTS` (sets `-Dsbt.rootdir=true -Dsbt.ci=true`, boot/global/Coursier paths, UTF-8, env-var config overrides), `GATLING_JAVA_OPTS` (`-XX:+HeapDumpOnOutOfMemoryError -XX:InitialRAMPercentage=50.0 -XX:MaxRAMPercentage=80.0 -XX:+UseG1GC`) |
| `gatling-maven-builder` / `-runtime` / `-debug` | `HOME=/home/nonroot`, `MAVEN_HOME=/usr/share/maven`, `MAVEN_CONFIG=/home/nonroot/.m2`, `MAVEN_OPTS="-Djava.awt.headless=true -Dfile.encoding=UTF-8"` |
| `gatling-gradle-builder` / `-runtime` / `-debug` | `HOME=/home/nonroot`, `GRADLE_HOME=/opt/gradle`, `GRADLE_USER_HOME=/home/nonroot/.gradle`, `GRADLE_OPTS="-Djava.awt.headless=true -Dfile.encoding=UTF-8"` |

### Debug Images (`gatling-{sbt,maven,gradle}-debug`)

Debug images layer `curl`, `git`, `jq`, `nc` (`netcat`), and `ps` (`procps`) onto the corresponding `gatling-<tool>-runtime` image. Use them for ad-hoc inspection only, not for production load runs.

Start an interactive shell (override the `bash -c` entrypoint):

```bash
docker run --rm -it --entrypoint /bin/bash galaxioteam/gatling-sbt-debug:21
```

Or run a single diagnostic command:

```bash
docker run --rm galaxioteam/gatling-maven-debug:21 \
  'curl -fsSI https://computer-database.gatling.io && jq --version'
```

### Base JDK Image (`galaxioteam/base-jdk`)

`galaxioteam/base-jdk` is a stripped `debian:bookworm-slim` image with:

- Eclipse Temurin JDK (`17` or `21`, with `src.zip`, `demo`, and `man` removed)
- `bash`, `ca-certificates`, `curl`
- `galaxio-cli` (`0.6.1`, SHA-256 verified)
- Non-root user `nonroot` (`65532:65532`), UTF-8 locale, and UTC timezone

## Running in Kubernetes

All Gatling runtime images are configured to run as non-root (`65532:65532`) and work under Kubernetes `restricted` Pod Security Standards (`runAsNonRoot: true`, `allowPrivilegeEscalation: false`, `capabilities.drop: ["ALL"]`, `seccompProfile.type: RuntimeDefault`, and `readOnlyRootFilesystem: true`).

### Hardened PodSpec Example

When `readOnlyRootFilesystem: true` is enabled, build tools still need writable storage for temporary files, build outputs, and cache lockfiles. Mounting an empty `emptyDir` directly onto `/home/nonroot/.m2`, `.gradle`, `.sbt`, or `.cache` **shadows the pre-warmed caches baked into the image**. The manifest below uses an `initContainer` to copy the pre-warmed cache into a writable `emptyDir` before the simulation starts:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: gatling-maven-run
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
    - name: seed-cache
      image: galaxioteam/gatling-maven-runtime:21-0.3.31
      args:
        - cp -a /home/nonroot/.m2/. /writable-m2/
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop:
            - ALL
      volumeMounts:
        - name: m2-cache
          mountPath: /writable-m2
  containers:
    - name: gatling
      image: galaxioteam/gatling-maven-runtime:21-0.3.31
      args:
        - cd /project && mvn -q gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop:
            - ALL
      volumeMounts:
        - name: project-src
          mountPath: /project
          readOnly: true
        - name: project-target
          mountPath: /project/target
        - name: m2-cache
          mountPath: /home/nonroot/.m2
        - name: tmp
          mountPath: /tmp
        - name: var-tmp
          mountPath: /var/tmp
  volumes:
    - name: project-src
      persistentVolumeClaim:
        claimName: gatling-project-src
    - name: project-target
      emptyDir: {}
    - name: m2-cache
      emptyDir: {}
    - name: tmp
      emptyDir: {}
    - name: var-tmp
      emptyDir: {}
```

### Writable Paths for `readOnlyRootFilesystem: true`

Every Gatling tool writes outside `/tmp` during compilation and test execution. Mount writable volumes (`emptyDir` in Kubernetes, `--tmpfs` or bind mounts in Docker) at the paths required for your build tool:

| Scope | Required writable paths | Purpose |
|---|---|---|
| All images (JVM / OS) | `/tmp`, `/var/tmp` | JVM `hsperfdata_nonroot`, JNA/native temp files, shell scratch files |
| `gatling-sbt-*` | `/project/target`, `/project/project/target`, `/home/nonroot/.sbt`, `/home/nonroot/.cache`, `/home/nonroot/.ivy2` | Compiled classes, Zinc analysis, metabuild targets, Gatling reports (`target/gatling`), sbt boot/global locks, Coursier and Ivy resolution state |
| `gatling-maven-*` | `/project/target`, `/home/nonroot/.m2` | Compiled classes, Gatling reports (`target/gatling`), Maven local repository metadata and lockfiles |
| `gatling-gradle-*` | `/project/build`, `/project/.gradle`, `/home/nonroot/.gradle` | Compiled classes, Gatling reports (`build/reports/gatling`), project-local Gradle state, `GRADLE_USER_HOME` caches, native libs, and lockfiles |

> **Preserving pre-warmed caches:** Do not mount an empty volume directly over `/home/nonroot/.sbt`, `/home/nonroot/.cache`, `/home/nonroot/.m2`, or `/home/nonroot/.gradle` without first seeding it from the image (as shown in the `seed-cache` `initContainer` above). Alternatively, if network downloads at runtime are acceptable, redirect cache paths into `/tmp` via `SBT_OPTS`, `-Dmaven.repo.local=/tmp/.m2/repository`, or `GRADLE_USER_HOME=/tmp/.gradle`.

## Agent Sandbox Images

These images stand outside the Gatling chain. Both are based on `nvcr.io/nvidia/base/ubuntu:24.04` (pinned by digest), support `linux/amd64` and `linux/arm64`, run as `nonroot:nonroot` (`65532:65532`), and set no `WORKDIR`, `ENTRYPOINT`, or `CMD`.

### `galaxioteam/galaxio-agent-runner`

Published on Docker Hub on releases (`<version>` and `v<version>`, multi-arch `linux/amd64` + `linux/arm64`). Contains the base sandbox tools for a Galaxio SDLC agent call:

- `git` (`2.43.0`), `gh` (`2.45.0`)
- Claude Code (`2.1.326`), Codex (`0.169.0`, with `codex-code-mode-host` and `rg`), and `agy` (`1.5.20`) in `/usr/local/bin`
- No JDK and no project build tools

Build locally for your host architecture (nothing is pushed; defaults to `galaxioteam/galaxio-agent-runner:local`):

```bash
scripts/build-agent-runner.sh
```

#### Extending `galaxio-agent-runner`

Layer repository-specific tools on top of a released runner tag:

```dockerfile
FROM galaxioteam/galaxio-agent-runner:0.3.31
USER root
RUN apt-get update \
 && apt-get install -y --no-install-recommends unzip \
 && rm -rf /var/lib/apt/lists/*
USER nonroot:nonroot
```

Reference the resulting image in `tenant.yaml` under `spec.sandbox.image`. Keep all runner CLIs in `/usr/local/bin` at their pinned versions and do not set `WORKDIR`; the engine runs the sandbox as UID `65532` and fails a call if a CLI is missing or has a different version.

### `galaxioteam/galaxio-agent-builder`

Built on `galaxio-agent-runner` with pinned, checksum-verified toolchains in `/usr/local/bin`:

| Ecosystem | Included tools |
|---|---|
| Java, Scala, Kotlin | Temurin JDK 25, sbt 1.13.1, Maven 3.9.16, Gradle 9.9.3 |
| Go | Go 1.27.4, golangci-lint 2.15.0 |
| TypeScript, JavaScript | Node.js 26.13.1 (with `npm`/`npx`), TypeScript 7.0.2 (`tsc`), bun 1.4.5 (`bun`/`bunx`) |
| Python | uv 0.13.10 (`uv`/`uvx`), Python 3.15.2 (`python`/`python3`), ruff 0.17.6 |
| Shell | shellcheck 0.11.0, shfmt 3.14.1 |
| Native & utilities | `build-essential` (`gcc`, `make`), `curl`, `jq`, `unzip`, `zip`, `xz` |

- `/usr/local/bin/java` is a wrapper (`resources/agent-java.sh`): inside an OpenShell sandbox it injects the proxy CA into a temporary JDK trust store copy, sets `-Duser.home="$HOME"`, and sets `-Djava.net.preferIPv4Stack=true` via `JDK_JAVA_OPTIONS` so dependency downloads and local daemons work. Outside that sandbox it invokes the JDK directly.
- The sandbox opens no package registries by default. Declare required hosts in `spec.sandbox.packages`:

| Ecosystem | Typical registry hosts |
|---|---|
| sbt | `repo1.maven.org` |
| Maven, Gradle | `repo.maven.apache.org`; Gradle plugins/wrapper: `plugins.gradle.org`, `plugins-artifacts.gradle.org`, `services.gradle.org` |
| TypeScript, JavaScript | `registry.npmjs.org` |
| Go | `proxy.golang.org`, `sum.golang.org` |
| Python | `pypi.org`, `files.pythonhosted.org` |

Build locally on top of the local runner (nothing is pushed):

```bash
scripts/build-agent-runner.sh
scripts/build-agent-builder.sh
```

## Building and Verifying Locally

### Building the Gatling Chain

Build from base to debug, passing matching `JAVA_VERSION` and `BASE_VERSION` / `BUILDER_VERSION` / `RUNTIME_VERSION` arguments:

```bash
# 1. Base JDK
docker build \
  --build-arg JAVA_VERSION=21 \
  -f java.Dockerfile \
  -t galaxioteam/base-jdk:21-local .

# 2. Builder (replace sbt with maven or gradle as needed)
docker build \
  --build-arg JAVA_VERSION=21 \
  --build-arg BASE_VERSION=local \
  -f gatling-sbt-builder.Dockerfile \
  -t galaxioteam/gatling-sbt-builder:21-local .

# 3. Runtime
docker build \
  --build-arg BUILDER_IMAGE=galaxioteam/gatling-sbt-builder \
  --build-arg BUILDER_VERSION=21-local \
  --build-arg BUILDER_TOOL=sbt \
  -f gatling-runtime.Dockerfile \
  -t galaxioteam/gatling-sbt-runtime:21-local .

# 4. Debug
docker build \
  --build-arg RUNTIME_IMAGE=galaxioteam/gatling-sbt-runtime \
  --build-arg RUNTIME_VERSION=21-local \
  -f gatling-debug.Dockerfile \
  -t galaxioteam/gatling-sbt-debug:21-local .
```

### Key Build Arguments

| Dockerfile | Argument | Default | Purpose |
|---|---|---|---|
| `java.Dockerfile` | `JAVA_VERSION` | `21` | Eclipse Temurin JDK major version (`17` or `21`) |
| `java.Dockerfile`, `gatling-sbt-builder.Dockerfile` | `GALAXIO_CLI_VERSION` | `0.6.1` | Version of `galaxio-cli` to download |
| `java.Dockerfile`, `gatling-sbt-builder.Dockerfile` | `GALAXIO_CLI_CHECKSUM` | `711075ad...` | SHA-256 checksum of `galaxio_<VERSION>_linux_amd64.tar.gz` (build fails on mismatch) |
| `gatling-*-builder.Dockerfile` | `BASE_VERSION` | `latest` | Tag suffix of `galaxioteam/base-jdk:${JAVA_VERSION}-${BASE_VERSION}` (pass a published version such as `0.3.31` or a local build suffix such as `local`) |
| `gatling-*-builder.Dockerfile` | `GATLING_VERSION` | `3.13.5` | Gatling version warmed into the build tool cache |
| `gatling-sbt-builder.Dockerfile` | `SBT_VERSION`, `GATLING_SBT_VERSION`, `PICATINNY_VERSION` | `1.11.3`, `4.18.1`, `1.12.3` | sbt, `gatling-sbt` plugin, and `gatling-picatinny` versions |
| `gatling-maven-builder.Dockerfile` | `MAVEN_VERSION` | `3.9.9` | Apache Maven version |
| `gatling-gradle-builder.Dockerfile` | `GRADLE_VERSION` | `8.10.2` | Gradle version |
| `gatling-runtime.Dockerfile` | `BUILDER_IMAGE`, `BUILDER_VERSION`, `BUILDER_TOOL` | `galaxioteam/gatling-sbt-builder`, `latest`, `sbt` | Parent builder image, tag, and tool identifier (`sbt`, `maven`, or `gradle`) |
| `gatling-debug.Dockerfile` | `RUNTIME_IMAGE`, `RUNTIME_VERSION` | `galaxioteam/gatling-sbt-runtime`, `latest` | Parent runtime image and tag |

To override `GALAXIO_CLI_VERSION`, fetch its SHA-256 from `https://github.com/galax-io/galaxio-cli/releases/download/v<VERSION>/checksums.txt` (the line for `galaxio_<VERSION>_linux_amd64.tar.gz`) and pass both arguments:

```bash
docker build \
  --build-arg JAVA_VERSION=21 \
  --build-arg BASE_VERSION=local \
  --build-arg GALAXIO_CLI_VERSION=0.6.1 \
  --build-arg GALAXIO_CLI_CHECKSUM=711075adfa5bd7fc188326ee4200177cfd13d997082ecc27b304e405ae035fea \
  -f gatling-sbt-builder.Dockerfile \
  -t galaxioteam/gatling-sbt-builder:21-local .
```

### Verification Scripts

Run the smoke test suite against any published runtime image (pulls the image and verifies non-root UID `65532`, build tool reachability, and entrypoint resolution):

```bash
tests/test_runtime_smoke.sh galaxioteam/gatling-sbt-runtime:21
```

Or run the broader integration check against any published JDK, builder, or runtime image:

```bash
tests/test_integration.sh galaxioteam/gatling-maven-builder:21 maven-builder
```

Minimal fixture projects used by CI smoke tests live under `tests/fixtures/{sbt,maven,gradle}`.

Docker Hub: [galaxioteam](https://hub.docker.com/u/galaxioteam)
