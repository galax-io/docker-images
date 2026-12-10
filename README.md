# docker-images

Container images for running Gatling load tests with sbt, Maven, and Gradle, plus sandbox images for Galaxio SDLC agents. Published images live under [galaxioteam on Docker Hub](https://hub.docker.com/u/galaxioteam).

> [!WARNING]
> Do not use the legacy `galaxioteam/gatling-runtime` or `galaxioteam/gatling-debug` repositories on Docker Hub. They use an old naming scheme and have not been updated since `v0.2.10` (May 2026). Use the per-tool repositories listed below instead: `galaxioteam/gatling-{sbt,maven,gradle}-runtime` and `galaxioteam/gatling-{sbt,maven,gradle}-debug`.

## Choose an image

Pick the image that matches your build tool and execution environment.

| Image | When to use | Tags | Architecture |
|---|---|---|---|
| `galaxioteam/base-jdk` | Base image with Eclipse Temurin JDK (`17` or `21`), `bash`, `curl`, and `galaxio-cli` for custom JVM containers. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-builder` | Compile or package Scala/sbt Gatling projects in CI, or use as a `FROM` stage in a custom multi-stage Dockerfile. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-maven-builder` | Compile or package Maven Gatling projects (Java, Kotlin, or Scala) in CI or multi-stage builds. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-builder` | Compile or package Gradle Gatling projects (Java, Kotlin, or Scala) in CI or multi-stage builds. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-runtime` | Run Scala/sbt Gatling simulations directly in Docker or Kubernetes using a shell command string. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-maven-runtime` | Run Maven Gatling simulations directly in Docker or Kubernetes using a shell command string. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-runtime` | Run Gradle Gatling simulations directly in Docker or Kubernetes using a shell command string. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-debug` | Troubleshoot sbt Gatling runs interactively (`curl`, `git`, `jq`, `nc`/`netcat`, `ps` added on top of the runtime). | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-maven-debug` | Troubleshoot Maven Gatling runs interactively (`curl`, `git`, `jq`, `nc`/`netcat`, `ps` added). | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-debug` | Troubleshoot Gradle Gatling runs interactively (`curl`, `git`, `jq`, `nc`/`netcat`, `ps` added). | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/galaxio-agent-runner` | Sandbox base image for Galaxio SDLC agent calls (`git`, `gh`, `rg`, Claude Code, Codex, and `agy`). | `<version>`, `v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/galaxio-agent-builder` | Agent sandbox image with Java, Go, TypeScript, Python, and shell toolchains pre-installed. | Local build only (not published to Docker Hub) | Host platform (`linux/amd64` or `linux/arm64`) |

Every Gatling image inherits from `debian:bookworm-slim` through `galaxioteam/base-jdk` and runs as the non-root user `nonroot` (UID `65532`, GID `65532`):

```text
java.Dockerfile (galaxioteam/base-jdk)
└── gatling-{sbt,maven,gradle}-builder.Dockerfile (galaxioteam/gatling-{sbt,maven,gradle}-builder)
    └── gatling-runtime.Dockerfile (galaxioteam/gatling-{sbt,maven,gradle}-runtime)
        └── gatling-debug.Dockerfile (galaxioteam/gatling-{sbt,maven,gradle}-debug)
```

The agent sandbox images (`galaxio-agent-runner.Dockerfile` and `galaxio-agent-builder.Dockerfile`) are separate from the Gatling chain and build on Ubuntu 24.04.

## Tags and architectures

Release workflows publish each Java and Gatling image with the following tags:

- **Pinned release tags (recommended for CI and Kubernetes):** `<java>-<version>` and `<java>-v<version>`, such as `21-0.3.31` and `21-v0.3.31`, or `17-0.3.31` for Java 17.
- **Mutable branch tags:** `17` and `21`, updated on every build of `main`.
- **Immutable commit tags:** `<java>-<sha>`, published alongside the mutable tag on `main` builds.

`galaxioteam/base-jdk` and all Gatling images are built for `linux/amd64` only. On Apple Silicon (`arm64`) or other non-x86 hosts, pass `--platform linux/amd64` to `docker pull` and `docker run`.

`galaxioteam/galaxio-agent-runner` is published on releases as a multi-architecture manifest (`linux/amd64` and `linux/arm64`) under `<version>` and `v<version>`.

Check [Docker Hub](https://hub.docker.com/u/galaxioteam) or the repository's [GitHub Releases](https://github.com/galax-io/docker-images/releases) for the latest published `<version>`.

## Run Gatling simulations

Each `galaxioteam/gatling-<tool>-runtime` image is a thin pass-through wrapper built directly on the matching `galaxioteam/gatling-<tool>-builder` image. It inherits the JDK, build tool, `galaxio-cli`, non-root user (`65532:65532`), and warmed dependency caches, sets `BUILDER_TOOL=<tool>`, and defines `ENTRYPOINT ["/bin/bash", "-c"]`.

Because `ENTRYPOINT` is `/bin/bash -c`, pass your shell command as a single quoted argument to `docker run`. Running a runtime image with no arguments only prints a usage hint; the images do not bundle a sample simulation.

### Maven

Pull the runtime image and mount your Maven Gatling project at `/project`:

```bash
docker pull galaxioteam/gatling-maven-runtime:21-0.3.31

docker run --rm \
  -v "$(pwd):/project" \
  galaxioteam/gatling-maven-runtime:21-0.3.31 \
  'cd /project && mvn -q gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation'
```

Compiled classes and Gatling HTML reports are written to `target/gatling/` inside your mounted project directory. If all project dependencies are already present in the warmed cache, add `-o` to run Maven offline.

### Gradle

Pull the runtime image and run `gatlingRun` with `--no-daemon` so the container exits cleanly without leaving a background daemon:

```bash
docker pull galaxioteam/gatling-gradle-runtime:21-0.3.31

docker run --rm \
  -v "$(pwd):/project" \
  galaxioteam/gatling-gradle-runtime:21-0.3.31 \
  'cd /project && gradle --no-daemon gatlingRun -Dgatling.simulationClass=computerdatabase.BasicSimulation'
```

Gradle writes build outputs and Gatling HTML reports to `build/reports/gatling/` inside `/project`.

### sbt

Pull the runtime image and run a Gatling simulation through sbt:

```bash
docker pull galaxioteam/gatling-sbt-runtime:21-0.3.31

docker run --rm \
  -v "$(pwd):/project" \
  galaxioteam/gatling-sbt-runtime:21-0.3.31 \
  'cd /project && sbt "Gatling / testOnly computerdatabase.BasicSimulation"'
```

sbt writes compiled classes and Gatling HTML reports to `target/gatling/` inside `/project`.

### Run a debug image

The `galaxioteam/gatling-{sbt,maven,gradle}-debug` images add `curl`, `git`, `jq`, `nc` (`netcat`), and `ps` (`procps`) on top of the corresponding runtime image. Use them for ad-hoc inspection only, not for scheduled production load runs.

To open an interactive shell with your project mounted, override the entrypoint:

```bash
docker run --rm -it \
  --entrypoint /bin/bash \
  -v "$(pwd):/project" \
  galaxioteam/gatling-maven-debug:21-0.3.31
```

## Builder images: inputs and outputs

Use `galaxioteam/gatling-{sbt,maven,gradle}-builder` directly when you want a CI build container or a `FROM` stage in your own Dockerfile without the runtime wrapper's `ENTRYPOINT ["/bin/bash", "-c"]`.

### What each builder provides

All builders inherit `galaxioteam/base-jdk` (`debian:bookworm-slim`, Eclipse Temurin JDK `17` or `21` with `src.zip`/`demo`/`man` removed, `bash`, `ca-certificates`, `curl`, `galaxio-cli` `0.6.1`, UTF-8 locale `C.UTF-8`, timezone `UTC`, `WORKDIR /home/nonroot`, and `USER nonroot:nonroot` at `65532:65532`).

| Builder image | Installed tools and warmed versions | Warmed cache path | Key environment variables |
|---|---|---|---|
| `galaxioteam/gatling-sbt-builder` | sbt `1.11.3`, Scala `2.13.16`, Gatling `3.13.5`, `sbt-gatling` `4.18.1`, `gatling-picatinny` `1.12.3` (warmed with Kafka, JDBC, and AMQP plugins via `galaxio template init`) | `/home/nonroot/.sbt`, `/home/nonroot/.cache/coursier/v1` | `SBT_HOME`, `COURSIER_CACHE`, `SCALA_HOME`, `SBT_OPTS`, `GATLING_JAVA_OPTS`, `JAVA_OPTS_COMMON` |
| `galaxioteam/gatling-maven-builder` | Maven `3.9.9`, Gatling `3.13.5`, `gatling-maven-plugin` `4.16.3` | `/home/nonroot/.m2` | `MAVEN_HOME`, `MAVEN_CONFIG`, `MAVEN_OPTS`, `JAVA_OPTS_COMMON` |
| `galaxioteam/gatling-gradle-builder` | Gradle `8.10.2`, Gatling `3.13.5`, `io.gatling.gradle` `3.13.5.4` | `/home/nonroot/.gradle` | `GRADLE_HOME`, `GRADLE_USER_HOME`, `GRADLE_OPTS`, `JAVA_OPTS_COMMON` |

Every builder sets `JAVA_OPTS_COMMON="-Dconfig.override_with_env_vars=true -Dfile.encoding=UTF-8"`. The sbt builder also configures `GATLING_JAVA_OPTS` with `-XX:+UseG1GC`, `-XX:+HeapDumpOnOutOfMemoryError`, `-XX:InitialRAMPercentage=50.0`, and `-XX:MaxRAMPercentage=80.0`.

### Build arguments and local builds

Each Dockerfile accepts build arguments to override versions or chain local images:

| Dockerfile | Build argument | Default | Purpose |
|---|---|---|---|
| `java.Dockerfile` | `JAVA_VERSION` | `21` | Eclipse Temurin JDK major version (`17` or `21`). |
| `java.Dockerfile` | `GALAXIO_CLI_VERSION` | `0.6.1` | Version of `galaxio-cli` downloaded from GitHub Releases. |
| `java.Dockerfile` | `GALAXIO_CLI_CHECKSUM` | _(pinned in Dockerfile)_ | SHA-256 checksum of `galaxio_<VERSION>_linux_amd64.tar.gz`. |
| `gatling-sbt-builder.Dockerfile` | `JAVA_VERSION`, `BASE_VERSION` | `21`, `latest` | Selects `galaxioteam/base-jdk:${JAVA_VERSION}-${BASE_VERSION}`. |
| `gatling-sbt-builder.Dockerfile` | `SBT_VERSION`, `GATLING_VERSION`, `GATLING_SBT_VERSION`, `PICATINNY_VERSION` | `1.11.3`, `3.13.5`, `4.18.1`, `1.12.3` | Versions used to warm the sbt and Coursier caches. |
| `gatling-sbt-builder.Dockerfile` | `GALAXIO_CLI_VERSION`, `GALAXIO_CLI_CHECKSUM` | `0.6.1`, _(pinned)_ | `galaxio-cli` version and SHA-256 checksum used during the warmup stage. |
| `gatling-maven-builder.Dockerfile` | `JAVA_VERSION`, `BASE_VERSION`, `MAVEN_VERSION`, `GATLING_VERSION` | `21`, `latest`, `3.9.9`, `3.13.5` | Base JDK tag and versions warmed into `/home/nonroot/.m2`. |
| `gatling-gradle-builder.Dockerfile` | `JAVA_VERSION`, `BASE_VERSION`, `GRADLE_VERSION`, `GATLING_VERSION` | `21`, `latest`, `8.10.2`, `3.13.5` | Base JDK tag and versions warmed into `/home/nonroot/.gradle`. |
| `gatling-runtime.Dockerfile` | `BUILDER_IMAGE`, `BUILDER_VERSION`, `BUILDER_TOOL` | `galaxioteam/gatling-sbt-builder`, `latest`, `sbt` | Selects the parent builder image and sets `BUILDER_TOOL`. |
| `gatling-debug.Dockerfile` | `RUNTIME_IMAGE`, `RUNTIME_VERSION` | `galaxioteam/gatling-sbt-runtime`, `latest` | Selects the parent runtime image. |

To build a full local chain (for example, Maven on Java 21) from the repository root:

```bash
# 1. Build base-jdk
docker build \
  --build-arg JAVA_VERSION=21 \
  -f java.Dockerfile \
  -t galaxioteam/base-jdk:21-local .

# 2. Build the Maven builder on top of the local base-jdk
docker build \
  --build-arg JAVA_VERSION=21 \
  --build-arg BASE_VERSION=local \
  -f gatling-maven-builder.Dockerfile \
  -t galaxioteam/gatling-maven-builder:21-local .

# 3. Build the Maven runtime wrapper
docker build \
  --build-arg BUILDER_IMAGE=galaxioteam/gatling-maven-builder \
  --build-arg BUILDER_VERSION=21-local \
  --build-arg BUILDER_TOOL=maven \
  -f gatling-runtime.Dockerfile \
  -t galaxioteam/gatling-maven-runtime:21-local .

# 4. Build the Maven debug image
docker build \
  --build-arg RUNTIME_IMAGE=galaxioteam/gatling-maven-runtime \
  --build-arg RUNTIME_VERSION=21-local \
  -f gatling-debug.Dockerfile \
  -t galaxioteam/gatling-maven-debug:21-local .
```

To verify a custom `GALAXIO_CLI_VERSION` before building `java.Dockerfile` or `gatling-sbt-builder.Dockerfile`:

1. Open `https://github.com/galax-io/galaxio-cli/releases/tag/v<VERSION>`.
2. Download `checksums.txt` from the release assets and copy the SHA-256 hash for `galaxio_<VERSION>_linux_amd64.tar.gz`.
3. Pass both `GALAXIO_CLI_VERSION` and `GALAXIO_CLI_CHECKSUM` as `--build-arg` values. The build fails at `sha256sum -c` if the downloaded archive does not match.

## Run in Kubernetes

All Gatling images run as UID `65532` (`nonroot`) and do not require root privileges or Linux capabilities. In Kubernetes, enforce a restricted `securityContext` with `readOnlyRootFilesystem: true`, dropped capabilities, `allowPrivilegeEscalation: false`, and `RuntimeDefault` seccomp, and pin an immutable `<java>-<version>` image tag (or digest).

The following `Pod` manifest runs a Maven Gatling simulation with a read-only root filesystem and mounts your project from a `PersistentVolumeClaim`:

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
  containers:
    - name: gatling
      image: galaxioteam/gatling-maven-runtime:21-0.3.31
      args:
        - "cd /project && mvn -o -q gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation"
      env:
        - name: MAVEN_OPTS
          value: "-Djava.awt.headless=true -Dfile.encoding=UTF-8 -Djava.util.prefs.userRoot=/tmp"
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop:
            - ALL
      volumeMounts:
        - name: tmp
          mountPath: /tmp
        - name: project
          mountPath: /project
  volumes:
    - name: tmp
      emptyDir: {}
    - name: project
      persistentVolumeClaim:
        claimName: gatling-project-pvc
```

### Writable paths for a read-only root filesystem

Build tools write lock files, native libraries, compiled classes, and Gatling reports outside `/tmp`. The table below lists the writable paths required when running with `readOnlyRootFilesystem: true` (or `docker run --read-only`), verified against the repository's test fixtures in `tests/fixtures/`.

| Tool | Writable paths required | Why the tool writes there | Notes for read-only containers |
|---|---|---|---|
| All Gatling images | `/tmp` (must allow execution, no `noexec`) | JVM temporary files (`hsperfdata_*`), Jansi and Gradle native libraries, and Gatling scratch files. | Kubernetes `emptyDir` allows execution by default. In Docker, use `--tmpfs /tmp:exec` because `--tmpfs /tmp` defaults to `noexec` and breaks `libjansi.so`. Set `-Djava.util.prefs.userRoot=/tmp` to silence Java's `FileSystemPreferences` warning on read-only `/home/nonroot`. |
| Maven (`gatling-maven-runtime`) | `/project/target` (or writable `/project`); `/home/nonroot/.m2` only for online dependency resolution | Compiled test classes and Gatling reports (`target/gatling/`). | Offline runs (`mvn -o`) work with the image's read-only `/home/nonroot/.m2` cache. For online builds that download new artifacts, seed a writable volume from `/home/nonroot/.m2` or pass `-Dmaven.repo.local=/tmp/.m2`. |
| Gradle (`gatling-gradle-runtime`) | `/project/build`, `/project/.gradle`, and `/home/nonroot/.gradle` (must allow execution) | Build outputs, Gatling reports (`build/reports/gatling/`), project Gradle state, and `libnative-platform.so.lock` inside `GRADLE_USER_HOME`. | Gradle fails on startup if `/home/nonroot/.gradle` is read-only. Mounting an empty `emptyDir` directly over `/home/nonroot/.gradle` hides the warmed cache; copy `/home/nonroot/.gradle` into an `emptyDir` in an `initContainer` (or point `GRADLE_USER_HOME` to a seeded writable volume) to keep both `readOnlyRootFilesystem: true` and warmed caches. |
| sbt (`gatling-sbt-runtime`) | `/project/target`, `/project/project/target`, `/home/nonroot/.sbt`, and `/home/nonroot/.cache/coursier/v1` | Compiled classes, meta-build outputs, Gatling reports (`target/gatling/`), `sbt.boot.lock` under `/home/nonroot/.sbt/boot`, and Coursier lock/cache files. | sbt fails on startup if `/home/nonroot/.sbt/boot` is read-only. As with Gradle, mounting empty volumes directly over `/home/nonroot/.sbt` and `/home/nonroot/.cache` hides the warmed caches; seed writable `emptyDir` volumes in an `initContainer` to preserve the pre-warmed dependencies. |

## Agent sandbox images

The repository also maintains two sandbox images outside the Gatling chain for Galaxio SDLC agent execution.

### `galaxioteam/galaxio-agent-runner`

Built from `galaxio-agent-runner.Dockerfile` on digest-pinned Ubuntu 24.04 for `linux/amd64` and `linux/arm64`. It runs as non-root user `65532`, sets no `WORKDIR`, `ENTRYPOINT`, or `CMD`, and includes:

- `git`, `gh`, and `rg` (ripgrep)
- Claude Code (`2.1.326`), Codex (`0.169.0`, with `codex-code-mode-host`), and `agy` (`1.5.20`) in `/usr/local/bin`
- No JDK and no project build tools

Build locally (nothing is pushed) as `galaxioteam/galaxio-agent-runner:local` or a custom tag:

```bash
scripts/build-agent-runner.sh
```

To add your own tools on top of the runner, keep the existing binaries in `/usr/local/bin`, return to `nonroot:nonroot`, and avoid setting `WORKDIR`:

```dockerfile
FROM galaxioteam/galaxio-agent-runner:<version>
USER root
RUN apt-get update && apt-get install -y --no-install-recommends unzip && rm -rf /var/lib/apt/lists/*
USER nonroot:nonroot
```

Reference the resulting image in your tenant's `tenant.yaml` under `spec.sandbox.image`.

### `galaxioteam/galaxio-agent-builder`

Built locally from `galaxio-agent-builder.Dockerfile` on top of `galaxio-agent-runner` for your host platform (not published to Docker Hub by the release workflow). Every tool is pinned, checksum-verified at build time, and exposed in `/usr/local/bin`:

| Ecosystem | Tools |
|---|---|
| Java, Scala, Kotlin | Temurin JDK 25, sbt 1.13.1, Maven 3.9.16, Gradle 9.9.3 |
| Go | Go 1.27.4, golangci-lint 2.15.0 |
| TypeScript, JavaScript | Node.js 26.13.1, TypeScript 7.0.2, bun 1.4.5 |
| Python | uv 0.13.10, Python 3.15.2, ruff 0.17.6 |
| Shell | shellcheck 0.11.0, shfmt 3.14.1 |
| System build utilities | `build-essential` (`gcc`, `make`), `curl`, `jq`, `unzip`, `zip`, `xz` |

`/usr/local/bin/java` is a wrapper (`resources/agent-java.sh`). Inside an OpenShell sandbox that provides a proxy CA certificate, it builds a temporary trust store containing that CA and exports `JDK_JAVA_OPTIONS` with the trust store, `-Duser.home="$HOME"`, and `-Djava.net.preferIPv4Stack=true`. Outside that sandbox, it executes the JDK `java` binary directly.

The sandbox does not open package registries automatically. Configure the hosts your repositories need in `spec.sandbox.packages`:

| Ecosystem | Registry hosts |
|---|---|
| sbt | `repo1.maven.org` |
| Maven, Gradle | `repo.maven.apache.org`; for Gradle plugins and wrapper: `plugins.gradle.org`, `plugins-artifacts.gradle.org`, `services.gradle.org` |
| TypeScript, JavaScript | `registry.npmjs.org` |
| Go | `proxy.golang.org`, `sum.golang.org` |
| Python | `pypi.org`, `files.pythonhosted.org` |

Build locally after building the runner (nothing is pushed):

```bash
scripts/build-agent-runner.sh
scripts/build-agent-builder.sh
```
