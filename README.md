# Galaxio Docker images

Galaxio publishes container images on [Docker Hub under `galaxioteam`](https://hub.docker.com/u/galaxioteam) for Java builds, Gatling performance tests, and Galaxio SDLC agent sandboxes. Each Gatling image includes an Eclipse Temurin JDK, a build tool with warmed dependency caches, and `galaxio-cli`, and each image runs as user `nonroot` (UID 65532) on `debian:bookworm-slim`.

## Published images

Choose a runtime image when you want to run Gatling simulations directly, and choose a builder image when you want a base stage for your own Dockerfile or CI job. Choose a debug image when you need shell utilities to inspect a failing run.

| Image | When to use | Tags | Architecture |
|---|---|---|---|
| `galaxioteam/base-jdk` | Build custom Java images on `debian:bookworm-slim` with Eclipse Temurin JDK and `galaxio-cli` | `17`, `21`, `17-<version>`, `21-<version>`, `17-v<version>`, `21-v<version>`, `17-<sha>`, `21-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-builder` | Compile Scala Gatling projects with sbt 1.11.3, Gatling 3.13.5, and warmed sbt and Coursier caches | `17`, `21`, `17-<version>`, `21-<version>`, `17-v<version>`, `21-v<version>`, `17-<sha>`, `21-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-maven-builder` | Compile Java, Kotlin, or Scala Gatling projects with Maven 3.9.9, Gatling 3.13.5, and a warmed `.m2` cache | `17`, `21`, `17-<version>`, `21-<version>`, `17-v<version>`, `21-v<version>`, `17-<sha>`, `21-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-builder` | Compile Java, Kotlin, or Scala Gatling projects with Gradle 8.10.2, Gatling 3.13.5, and a warmed Gradle cache | `17`, `21`, `17-<version>`, `21-<version>`, `17-v<version>`, `21-v<version>`, `17-<sha>`, `21-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-runtime` | Run sbt Gatling simulations through a `/bin/bash -c` entrypoint with warmed sbt and Coursier caches | `17`, `21`, `17-<version>`, `21-<version>`, `17-v<version>`, `21-v<version>`, `17-<sha>`, `21-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-maven-runtime` | Run Maven Gatling simulations through a `/bin/bash -c` entrypoint with a warmed `.m2` cache | `17`, `21`, `17-<version>`, `21-<version>`, `17-v<version>`, `21-v<version>`, `17-<sha>`, `21-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-runtime` | Run Gradle Gatling simulations through a `/bin/bash -c` entrypoint with a warmed Gradle cache | `17`, `21`, `17-<version>`, `21-<version>`, `17-v<version>`, `21-v<version>`, `17-<sha>`, `21-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-debug` | Inspect failing sbt Gatling runs with `curl`, `git`, `jq`, `nc`, and `ps` | `17`, `21`, `17-<version>`, `21-<version>`, `17-v<version>`, `21-v<version>`, `17-<sha>`, `21-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-maven-debug` | Inspect failing Maven Gatling runs with `curl`, `git`, `jq`, `nc`, and `ps` | `17`, `21`, `17-<version>`, `21-<version>`, `17-v<version>`, `21-v<version>`, `17-<sha>`, `21-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-debug` | Inspect failing Gradle Gatling runs with `curl`, `git`, `jq`, `nc`, and `ps` | `17`, `21`, `17-<version>`, `21-<version>`, `17-v<version>`, `21-v<version>`, `17-<sha>`, `21-<sha>` | `linux/amd64` |
| `galaxioteam/galaxio-agent-runner` | Run Galaxio SDLC agent calls with `git`, `gh`, Claude Code, Codex, and `agy` | `<version>`, `v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/galaxio-agent-builder` | Build locally on `galaxio-agent-runner` with Java, Go, Node.js, Python, and shell toolchains | Local build only (`local` by default) | `linux/amd64`, `linux/arm64` |

Pushes to `main` publish the moving Java tags (`17` and `21`) and immutable commit tags (`17-<sha>` and `21-<sha>`) for `base-jdk` and all Gatling images. Releases publish versioned tags in both forms, such as `21-0.3.31` and `21-v0.3.31`, so you can pin a fixed release in CI and Kubernetes manifests. Pin a release tag or an image digest in production jobs instead of the moving `17` or `21` tags.

### Abandoned repositories on Docker Hub

Do not pull `galaxioteam/gatling-runtime` or `galaxioteam/gatling-debug` from Docker Hub. Both repositories come from an older naming scheme, and neither repository has received an update since `v0.2.10` on May 24, 2026. Pull the image for your build tool instead, such as `galaxioteam/gatling-sbt-runtime`, `galaxioteam/gatling-maven-runtime`, or `galaxioteam/gatling-gradle-runtime`, or the matching `-debug` image.

Docker Hub also has no `galaxioteam/java` repository. The published Java base image is `galaxioteam/base-jdk`.

## Image hierarchy

Every Gatling image builds on `debian:bookworm-slim` through a chain of base, builder, runtime, and debug images, while the agent sandbox images stand apart on Ubuntu 24.04. The `galaxioteam/galaxio` image from [galax-io/galaxio-cli](https://github.com/galax-io/galaxio-cli) is not a parent of any image in the repository.

```text
java.Dockerfile (galaxioteam/base-jdk)
└── gatling-{sbt,maven,gradle}-builder.Dockerfile (galaxioteam/gatling-{sbt,maven,gradle}-builder)
    └── gatling-runtime.Dockerfile (galaxioteam/gatling-{sbt,maven,gradle}-runtime)
        └── gatling-debug.Dockerfile (galaxioteam/gatling-{sbt,maven,gradle}-debug)
```

Every image in the Gatling chain shares the same base runtime settings. Each image runs as user `nonroot` with UID 65532 and GID 65532, and it sets `WORKDIR /home/nonroot`. Every image also uses UTF-8 (`LANG=C.UTF-8` and `LC_ALL=C.UTF-8`) and sets `TZ=UTC`. Moreover, `base-jdk` installs `bash`, `ca-certificates`, `curl`, Eclipse Temurin JDK 17 or 21, and `galaxio-cli` 0.6.1.

## Running Gatling simulations

Each runtime image (`gatling-sbt-runtime`, `gatling-maven-runtime`, and `gatling-gradle-runtime`) is a thin wrapper over the matching builder image. It inherits the JDK, the build tool, the warmed caches, and user `nonroot` from its builder image, and it adds `ENV BUILDER_TOOL` (`sbt`, `maven`, or `gradle`) and `ENTRYPOINT ["/bin/bash", "-c"]`.

The runtime images do not include a sample Gatling simulation. Running a runtime image without arguments only prints a usage hint and exits. To run a simulation, mount your Gatling project directory into the container and pass a single shell command string to `docker run`.

### Running with sbt

Pull the sbt runtime image for Java 21 (or replace `21` with `17` or a release tag like `21-0.3.31`), and run your simulation from the mounted project directory:

```bash
docker pull galaxioteam/gatling-sbt-runtime:21
docker run --rm \
  -v "$(pwd):/project" \
  galaxioteam/gatling-sbt-runtime:21 \
  'cd /project && sbt "Gatling / testOnly computerdatabase.BasicSimulation"'
```

Gatling writes compiled classes and HTML reports under `target/gatling` inside your mounted project directory.

### Running with Maven

Pull the Maven runtime image, and pass the `mvn gatling:test` command as one string:

```bash
docker pull galaxioteam/gatling-maven-runtime:21
docker run --rm \
  -v "$(pwd):/project" \
  galaxioteam/gatling-maven-runtime:21 \
  'cd /project && mvn -q gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation'
```

Add `-o` to the `mvn` command to run offline when your project uses only Gatling 3.13.5 and `gatling-maven-plugin` 4.16.3 dependencies already in `/home/nonroot/.m2`. Gatling writes compiled classes and HTML reports under `target/gatling` inside your mounted project directory.

### Running with Gradle

Pull the Gradle runtime image, and run `gradle --no-daemon gatlingRun` inside your mounted project directory:

```bash
docker pull galaxioteam/gatling-gradle-runtime:21
docker run --rm \
  -v "$(pwd):/project" \
  galaxioteam/gatling-gradle-runtime:21 \
  'cd /project && gradle --no-daemon gatlingRun -Dgatling.simulationClass=computerdatabase.BasicSimulation'
```

Pass `--no-daemon` in containers so Gradle exits cleanly without leaving a background daemon running. Gatling writes compiled classes and HTML reports under `build/reports/gatling` inside your mounted project directory.

### Inspecting a failing run with debug images

Each debug image (`gatling-sbt-debug`, `gatling-maven-debug`, and `gatling-gradle-debug`) extends the matching runtime image with `curl`, `git`, `jq`, `nc` (symlinked as `netcat`), and `ps`. Use a debug image only for interactive inspection or troubleshooting, not for normal load test runs:

```bash
docker pull galaxioteam/gatling-maven-debug:21
docker run --rm -it \
  -v "$(pwd):/project" \
  galaxioteam/gatling-maven-debug:21 \
  'cd /project && exec bash'
```

## Using builder images

Use `gatling-sbt-builder`, `gatling-maven-builder`, or `gatling-gradle-builder` when you want to run build commands directly without the `/bin/bash -c` runtime entrypoint, or when you want to bake a Gatling project into your own image. Builder images define no custom `ENTRYPOINT`, so you pass the build tool and its arguments directly to `docker run`:

```bash
docker run --rm \
  -v "$(pwd):/project" \
  -w /project \
  galaxioteam/gatling-maven-builder:21 \
  mvn -q -DskipTests test-compile
```

You can also copy your simulations into a custom image built from a runtime or builder image so the container carries the project files without a host bind mount:

```dockerfile
FROM galaxioteam/gatling-maven-runtime:21-0.3.31
WORKDIR /project
COPY --chown=65532:65532 pom.xml ./
COPY --chown=65532:65532 src ./src
RUN mvn -q -o -DskipTests test-compile
```

### Builder inputs, warmed caches, and outputs

Every builder image reads your project files from the working directory you mount or copy in, and each image reads JVM and build tool flags from its environment variables. Each builder image writes compiled artifacts and Gatling reports into the standard output directory of its build tool.

| Builder image | Warmed cache paths | Default tool and plugin versions | Key environment variables | Project output paths |
|---|---|---|---|---|
| `galaxioteam/gatling-sbt-builder` | `/home/nonroot/.sbt`, `/home/nonroot/.cache/coursier/v1` | sbt 1.11.3, Scala 2.13, Gatling 3.13.5, `gatling-sbt` 4.18.1, `gatling-picatinny` 1.12.3 (Kafka, JDBC, and AMQP templates) | `SBT_HOME`, `COURSIER_CACHE`, `SBT_OPTS`, `GATLING_JAVA_OPTS`, `JAVA_OPTS_COMMON` | `<project>/target`, `<project>/project/target` |
| `galaxioteam/gatling-maven-builder` | `/home/nonroot/.m2` | Maven 3.9.9, Gatling 3.13.5, `gatling-maven-plugin` 4.16.3 | `MAVEN_HOME`, `MAVEN_CONFIG`, `MAVEN_OPTS`, `JAVA_OPTS_COMMON` | `<project>/target` |
| `galaxioteam/gatling-gradle-builder` | `/home/nonroot/.gradle` | Gradle 8.10.2, Gatling 3.13.5, `io.gatling.gradle` 3.13.5.4 | `GRADLE_HOME`, `GRADLE_USER_HOME`, `GRADLE_OPTS`, `JAVA_OPTS_COMMON` | `<project>/build`, `<project>/.gradle` |

## Running in Kubernetes with a read-only root filesystem

Every Gatling image runs as user `nonroot` (UID 65532, GID 65532), so pods can enforce `runAsNonRoot: true`, drop all Linux capabilities, disable privilege escalation, and use the `RuntimeDefault` seccomp profile. When you also enable `readOnlyRootFilesystem: true` (or Docker `--read-only`), you must mount writable volumes for the directories that the JVM and the build tool write to.

### Writable paths for a read-only root filesystem

Mounting only `/tmp` is not enough for all three build tools, and mounting `/tmp` with `noexec` breaks native libraries unpacked by Gatling and Maven at runtime. In Docker, `--tmpfs /tmp` sets `noexec` by default and causes `UnsatisfiedLinkError` when Jansi and Netty (`netty_tcnative`) load shared objects from `/tmp`, so pass `--tmpfs /tmp:rw,exec` instead. In Kubernetes, an `emptyDir` volume allows execution by default.

| Tool | Required writable paths | Notes for warmed caches |
|---|---|---|
| All tools | `/tmp` (must allow execution) | JVM performance data, temporary files, and Jansi and Netty native shared libraries go here. |
| Maven | `<project>/target` | `/home/nonroot/.m2` can stay read-only when running offline (`mvn -o`) with dependencies already in the warmed cache. If Maven must download extra artifacts, point `-Dmaven.repo.local` to a writable directory or copy `/home/nonroot/.m2` into an `emptyDir` volume in an init container. |
| Gradle | `<project>/build`, `<project>/.gradle`, `/home/nonroot/.gradle` | Gradle extracts `libnative-platform.so` and writes locks inside `GRADLE_USER_HOME` (`/home/nonroot/.gradle`) at startup, so a read-only `/home/nonroot/.gradle` makes Gradle fail before the build starts. Mounting an empty volume directly over `/home/nonroot/.gradle` hides the warmed cache, so copy `/home/nonroot/.gradle` into an `emptyDir` volume in an init container or set `GRADLE_USER_HOME` to a writable volume when network access is allowed. |
| sbt | `<project>/target`, `<project>/project/target`, `/home/nonroot/.sbt`, `/home/nonroot/.cache/coursier/v1` | sbt writes boot state and lock files under `/home/nonroot/.sbt` and writes extra artifacts or locks under `/home/nonroot/.cache/coursier/v1` (and `/home/nonroot/.ivy2` when Ivy runs). Copy `/home/nonroot/.sbt` and `/home/nonroot/.cache` into an `emptyDir` volume in an init container if you want both a read-only root filesystem and the warmed cache. |

### Kubernetes PodSpec example

The manifest below runs a Maven Gatling simulation in Kubernetes with a read-only root filesystem, dropped capabilities, `allowPrivilegeEscalation: false`, `RuntimeDefault` seccomp, and UID and GID 65532. Mount a writable project workspace at `/project` (for example a PersistentVolumeClaim or an `emptyDir` populated by an init container), and pin a release tag from Docker Hub. If you mount `/project` read-only instead, make sure the output mountpoint directory (such as `/project/target`) already exists on the project volume, or redirect the build output directory to a separate writable volume:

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
        - >-
          cd /project &&
          mvn -q -o gatling:test
          -Dgatling.simulationClass=computerdatabase.BasicSimulation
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
        claimName: gatling-project-workspace
```

To adapt the PodSpec for `galaxioteam/gatling-gradle-runtime` or `galaxioteam/gatling-sbt-runtime`, add an `initContainers` step using the same image to copy `/home/nonroot/.gradle` (or `/home/nonroot/.sbt` and `/home/nonroot/.cache`) into an `emptyDir` volume, and mount the populated `emptyDir` volume on the main container.

## Building images locally

You can build any image in the repository locally with `docker build`. Build the images in dependency order if you want every layer to come from local builds instead of pulling parent images from Docker Hub.

First, build `galaxioteam/base-jdk` from `java.Dockerfile` for Java 21 (or pass `--build-arg JAVA_VERSION=17` for Java 17):

```bash
docker build \
  --build-arg JAVA_VERSION=21 \
  -f java.Dockerfile \
  -t galaxioteam/base-jdk:21-local .
```

Second, build the builder image for your tool while pointing `BASE_VERSION` to your local `base-jdk` tag:

```bash
docker build --build-arg JAVA_VERSION=21 --build-arg BASE_VERSION=local \
  -f gatling-sbt-builder.Dockerfile -t galaxioteam/gatling-sbt-builder:21-local .

docker build --build-arg JAVA_VERSION=21 --build-arg BASE_VERSION=local \
  -f gatling-maven-builder.Dockerfile -t galaxioteam/gatling-maven-builder:21-local .

docker build --build-arg JAVA_VERSION=21 --build-arg BASE_VERSION=local \
  -f gatling-gradle-builder.Dockerfile -t galaxioteam/gatling-gradle-builder:21-local .
```

Third, build the runtime image and the debug image on top of your local builder image, replacing `maven` with `sbt` or `gradle` as needed:

```bash
docker build \
  --build-arg BUILDER_IMAGE=galaxioteam/gatling-maven-builder \
  --build-arg BUILDER_VERSION=21-local \
  --build-arg BUILDER_TOOL=maven \
  -f gatling-runtime.Dockerfile \
  -t galaxioteam/gatling-maven-runtime:21-local .

docker build \
  --build-arg RUNTIME_IMAGE=galaxioteam/gatling-maven-runtime \
  --build-arg RUNTIME_VERSION=21-local \
  -f gatling-debug.Dockerfile \
  -t galaxioteam/gatling-maven-debug:21-local .
```

### Overriding `galaxio-cli` in local builds

Both `java.Dockerfile` and `gatling-sbt-builder.Dockerfile` download `galaxio-cli` and verify its SHA-256 checksum before extracting the binary. If the checksum does not match, the build stops at `sha256sum -c`.

| Build argument | Default | Description |
|---|---|---|
| `GALAXIO_CLI_VERSION` | `0.6.1` | Version of `galaxio-cli` to download |
| `GALAXIO_CLI_CHECKSUM` | `711075adfa5bd7fc188326ee4200177cfd13d997082ecc27b304e405ae035fea` | SHA-256 checksum of `galaxio_<VERSION>_linux_amd64.tar.gz` |

First, open the `galaxio-cli` release page at `https://github.com/galax-io/galaxio-cli/releases/tag/v<VERSION>`. Second, download `checksums.txt` from the release assets and copy the SHA-256 hash for `galaxio_<VERSION>_linux_amd64.tar.gz`. Third, pass both arguments to `docker build`:

```bash
docker build \
  --build-arg GALAXIO_CLI_VERSION=0.6.1 \
  --build-arg GALAXIO_CLI_CHECKSUM=711075adfa5bd7fc188326ee4200177cfd13d997082ecc27b304e405ae035fea \
  -f gatling-sbt-builder.Dockerfile \
  -t galaxioteam/gatling-sbt-builder:21-local .
```

## Agent sandbox images

The repository also defines Ubuntu 24.04 sandbox images for Galaxio SDLC agent calls, and both images support `linux/amd64` and `linux/arm64`. Neither image belongs to the Gatling chain.

### Agent runner (`galaxioteam/galaxio-agent-runner`)

`galaxio-agent-runner.Dockerfile` builds `galaxioteam/galaxio-agent-runner` on an Ubuntu 24.04 base image pinned by digest. It installs `git`, `gh`, Claude Code, Codex (with `codex-code-mode-host` and `rg`), and `agy` in `/usr/local/bin` at the exact versions that the SDLC engine expects. Every CLI archive is verified by its SHA-512 checksum before extraction, and the container runs as user `nonroot` (UID 65532) with no JDK, no build tools, and no `WORKDIR`, `ENTRYPOINT`, or `CMD`.

Build the runner locally (nothing is pushed to Docker Hub) as `galaxioteam/galaxio-agent-runner:local` or a custom tag:

```bash
scripts/build-agent-runner.sh
```

To add extra tools for your own repositories, build a child image on top of a released `galaxio-agent-runner` tag:

```dockerfile
FROM galaxioteam/galaxio-agent-runner:<version>
USER root
RUN apt-get update && apt-get install -y --no-install-recommends unzip && rm -rf /var/lib/apt/lists/*
USER nonroot:nonroot
```

Reference your built image in `tenant.yaml` under `spec.sandbox.image`. Keep the installed CLIs in `/usr/local/bin`, and leave `WORKDIR` unset. The engine runs the sandbox as UID 65532, and it stops a call if a CLI is missing or has a different version.

### Agent builder (`galaxioteam/galaxio-agent-builder`)

`galaxio-agent-builder.Dockerfile` extends `galaxio-agent-runner` with the pinned language toolchains used across Galaxio SDLC repositories, placing every tool in `/usr/local/bin`.

| Ecosystem | Pinned tools |
|---|---|
| Java, Scala, Kotlin | Eclipse Temurin JDK 25, sbt 1.13.1, Maven 3.9.16, Gradle 9.9.3 |
| Go | Go 1.27.4, golangci-lint 2.15.0 |
| TypeScript, JavaScript | Node.js 26.13.1 LTS (with npm), TypeScript 7.0.2, bun 1.4.5 |
| Python | uv 0.13.10, Python 3.15.2, ruff 0.17.6 |
| Shell | shellcheck 0.11.0, shfmt 3.14.1 |
| C and archive tools | `build-essential` (`gcc`, `make`), `curl`, `jq`, `unzip`, `zip`, `xz-utils` |

Each downloaded archive is verified against its publisher checksum before extraction (TypeScript through bun registry integrity and Python through uv checksums), and the build fails if any tool does not report its pinned version. Moreover, `/usr/local/bin/java` is a wrapper script (`resources/agent-java.sh`). Inside an OpenShell sandbox, the wrapper copies the JDK trust store with the proxy certificate authority, sets `-Duser.home` to `HOME`, and enables `-Djava.net.preferIPv4Stack=true` through `JDK_JAVA_OPTIONS` so package downloads and local servers such as the Gradle daemon can start. Outside an OpenShell sandbox, the wrapper runs the JDK directly.

The sandbox allows no external package registries by default, so a tenant lists the hosts its repositories need under `spec.sandbox.packages`:

| Ecosystem | Common package hosts |
|---|---|
| sbt | `repo1.maven.org` |
| Maven, Gradle | `repo.maven.apache.org`, `plugins.gradle.org`, `plugins-artifacts.gradle.org`, `services.gradle.org` |
| TypeScript, JavaScript | `registry.npmjs.org` |
| Go | `proxy.golang.org`, `sum.golang.org` |
| Python | `pypi.org`, `files.pythonhosted.org` |

First, build the runner locally with `scripts/build-agent-runner.sh`. Second, build the builder image on top of the local runner:

```bash
scripts/build-agent-runner.sh
scripts/build-agent-builder.sh
```

Reference the resulting image in `tenant.yaml` under `spec.sandbox.image`. If a repository requires a different JDK or another toolchain, build a separate image directly on `galaxioteam/galaxio-agent-runner`.
