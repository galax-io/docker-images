# Galaxio Docker images

This repository builds and publishes container images under the
[`galaxioteam` Docker Hub organization](https://hub.docker.com/u/galaxioteam)
for running Gatling load tests with sbt, Maven, and Gradle, plus sandbox images
for Galaxio SDLC agents. Use this guide to choose the right image, pull and run
simulations, configure Kubernetes security settings, and build images from
source.

<!-- prettier-ignore -->
> [!WARNING]
> The `galaxioteam/gatling-runtime` and `galaxioteam/gatling-debug`
> repositories on Docker Hub are unmaintained legacy images from an older
> naming scheme (last pushed May 24, 2026 at `v0.2.10`). Don't use them in new
> projects. Use the per-tool images instead:
> `galaxioteam/gatling-{sbt,maven,gradle}-runtime` and
> `galaxioteam/gatling-{sbt,maven,gradle}-debug`.

## Image catalog

Each repository publishes images for a specific build tool and lifecycle stage.
Use the matrix below to pick the image that matches your toolchain, Java
version, and environment.

| Image | When to use | Published tags | Architecture |
| --- | --- | --- | --- |
| `galaxioteam/base-jdk` | Base image for custom JVM tooling or derived Gatling images with Eclipse Temurin JDK and `galaxio-cli`. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-builder` | CI jobs and multi-stage `Dockerfile` builds for Scala and sbt Gatling projects with warmed sbt, Coursier, and Picatinny caches. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-maven-builder` | CI jobs and multi-stage `Dockerfile` builds for Java, Kotlin, or Scala Maven Gatling projects with a warmed `.m2` repository. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-builder` | CI jobs and multi-stage `Dockerfile` builds for Java, Kotlin, or Scala Gradle Gatling projects with warmed Gradle caches. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-runtime` | Executing sbt Gatling simulations in containers or Kubernetes via a shell pass-through entrypoint. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-maven-runtime` | Executing Maven Gatling simulations in containers or Kubernetes via a shell pass-through entrypoint. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-runtime` | Executing Gradle Gatling simulations in containers or Kubernetes via a shell pass-through entrypoint. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-debug` | Ad-hoc troubleshooting of sbt Gatling containers with `curl`, `git`, `jq`, `nc`, and `ps`. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-maven-debug` | Ad-hoc troubleshooting of Maven Gatling containers with `curl`, `git`, `jq`, `nc`, and `ps`. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-debug` | Ad-hoc troubleshooting of Gradle Gatling containers with `curl`, `git`, `jq`, `nc`, and `ps`. | `17`, `21`, `<java>-<version>`, `<java>-v<version>`, `<java>-<sha>` | `linux/amd64` |
| `galaxioteam/galaxio-agent-runner` | Sandbox base image for Galaxio SDLC agent calls with `git`, `gh`, Claude Code, Codex, and `agy`. | `<version>`, `v<version>` (plus `-amd64`, `-arm64`) | `linux/amd64`, `linux/arm64` |
| `galaxioteam/galaxio-agent-builder` | Local build-capable agent sandbox on top of `galaxio-agent-runner` with Java, Go, TypeScript, Python, and shell toolchains. | Local build only (not pushed to Docker Hub by CI) | `linux/amd64`, `linux/arm64` |

### Tagging conventions

The release workflow tags `base-jdk` and all Gatling images by Java major
version (`17` or `21`), not with a `latest` tag. You must specify a tag when
pulling any image.

- **Release tags (`<java>-<version>` and `<java>-v<version>`):** Immutable tags
  published on every release, for example `21-0.3.31` and `21-v0.3.31`. We
  recommend pinning to a release tag or an image digest in CI and production.
- **Mutable branch tags (`17`, `21`):** Updated on every push to `main`. Use
  these only for local experimentation or tracking the latest `main` build.
- **Commit tags (`<java>-<sha>`):** Immutable tags pushed for each commit on
  `main`, useful for reproducing a specific build.
- **Agent runner tags (`<version>`, `v<version>`):** Multi-architecture
  manifest lists published on releases that join `<version>-amd64` and
  `<version>-arm64`.

Check [Galaxio on Docker Hub](https://hub.docker.com/u/galaxioteam) for the
latest published versions, digests, and compressed image sizes.

## Image hierarchy

Every Gatling image shares a Debian base (`debian:bookworm-slim`) and inherits
the same non-root user (`nonroot`, UID `65532`, GID `65532`). The [agent
sandbox images](#agent-sandbox-images) use Ubuntu 24.04 and stand outside this
chain.

```text
java.Dockerfile (galaxioteam/base-jdk)
└── gatling-{sbt,maven,gradle}-builder.Dockerfile (galaxioteam/gatling-*-builder)
    └── gatling-runtime.Dockerfile (galaxioteam/gatling-*-runtime)
        └── gatling-debug.Dockerfile (galaxioteam/gatling-*-debug)
```

This repository doesn't build distroless or minimal-userspace images. The sbt,
Maven, and Gradle launcher scripts rely on `bash` and standard POSIX utilities,
so the base image keeps the stripped `debian:bookworm-slim` userspace.
`galaxioteam/galaxio`, the image for
[galax-io/galaxio-cli](https://github.com/galax-io/galaxio-cli), isn't a parent
of any image here; instead, `java.Dockerfile` installs the verified `galaxio`
binary directly.

## Quick start with Gatling runtime images

The `galaxioteam/gatling-{sbt,maven,gradle}-runtime` images are thin,
pass-through wrappers around the matching `gatling-*-builder` images. Each
runtime image inherits the builder's JDK, build tool, pre-warmed caches, and
non-root user (`65532:65532`), exports `BUILDER_TOOL` (`sbt`, `maven`, or
`gradle`), and sets `ENTRYPOINT ["/bin/bash", "-c"]`.

<!-- prettier-ignore -->
> [!NOTE]
> The runtime images don't include a bundled sample simulation. Running a
> runtime image with no command only prints a usage hint. Mount your own
> Gatling project or bake it into a derived image.

Because the entrypoint is `["/bin/bash", "-c"]`, pass your entire command as a
single quoted string after the image name. Don't prefix it with `bash -c`.

### Run with sbt

Use `galaxioteam/gatling-sbt-runtime` to run Scala Gatling simulations with
warmed sbt, Coursier, and `gatling-picatinny` caches.

1. Pull a pinned release tag for your Java version:

   ```bash
   docker pull galaxioteam/gatling-sbt-runtime:21-0.3.31
   ```

2. From your sbt project root, mount the project and run your simulation:

   ```bash
   docker run --rm \
     -v "$(pwd):/project" \
     -w /project \
     galaxioteam/gatling-sbt-runtime:21-0.3.31 \
     'sbt "Gatling / testOnly computerdatabase.BasicSimulation"'
   ```

### Run with Maven

Use `galaxioteam/gatling-maven-runtime` to run Java, Kotlin, or Scala Maven
Gatling projects with a pre-warmed `/home/nonroot/.m2` repository.

1. Pull a pinned release tag for your Java version:

   ```bash
   docker pull galaxioteam/gatling-maven-runtime:21-0.3.31
   ```

2. From your Maven project root, mount the project and execute the Gatling
   plugin:

   ```bash
   docker run --rm \
     -v "$(pwd):/project" \
     -w /project \
     galaxioteam/gatling-maven-runtime:21-0.3.31 \
     'mvn -q gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation'
   ```

### Run with Gradle

Use `galaxioteam/gatling-gradle-runtime` to run Java, Kotlin, or Scala Gradle
Gatling projects with pre-warmed caches under `/home/nonroot/.gradle`.

1. Pull a pinned release tag for your Java version:

   ```bash
   docker pull galaxioteam/gatling-gradle-runtime:21-0.3.31
   ```

2. From your Gradle project root, mount the project and run `gatlingRun` with
   the daemon disabled:

   ```bash
   docker run --rm \
     -v "$(pwd):/project" \
     -w /project \
     galaxioteam/gatling-gradle-runtime:21-0.3.31 \
     'gradle --no-daemon gatlingRun -Dgatling.simulationClass=computerdatabase.BasicSimulation'
   ```

### Build a self-contained simulation image

For repeatable cluster runs without host bind mounts, package your project
into a derived image built on the matching runtime image. This example uses
Maven, and the same pattern applies to sbt and Gradle.

```dockerfile
FROM galaxioteam/gatling-maven-runtime:21-0.3.31

RUN mkdir -p /home/nonroot/project
WORKDIR /home/nonroot/project
COPY --chown=65532:65532 pom.xml ./
COPY --chown=65532:65532 src ./src

# Pre-compile test classes so container startup only executes the simulation.
RUN mvn -q -DskipTests test-compile

CMD ["mvn -q gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation"]
```

Build and run the derived image like any standard container:

```bash
docker build -t my-org/checkout-load-test:1.0.0 .
docker run --rm my-org/checkout-load-test:1.0.0
```

## Use builder and debug images

Beyond the runtime wrappers, this repository provides dedicated base, builder,
and debug images so you can keep CI builds, production execution, and
troubleshooting separate.

### Builder image inputs, caches, and outputs

Builder images (`galaxioteam/gatling-{sbt,maven,gradle}-builder`) don't set a
custom `ENTRYPOINT`, so you pass build commands directly or use them as stages
in CI pipelines and multi-stage Dockerfiles. Every builder runs as `nonroot`
(`65532:65532`) with `WORKDIR /home/nonroot` and UTF-8 defaults
(`LANG=C.UTF-8`, `LC_ALL=C.UTF-8`, `TZ=UTC`).

| Builder image | Tool versions (default) | Warmed cache paths | Key environment variables | Expected inputs and outputs |
| --- | --- | --- | --- | --- |
| `galaxioteam/gatling-sbt-builder` | sbt `1.11.3`, Scala `2.13.18`, Gatling `3.13.5`, `gatling-sbt` `4.18.1`, Picatinny `1.12.3`, `galaxio-cli` `0.6.1` | `/home/nonroot/.sbt`, `/home/nonroot/.cache/coursier/v1` | `SBT_HOME`, `COURSIER_CACHE`, `SCALA_HOME`, `SBT_OPTS`, `GATLING_JAVA_OPTS` | Input: mounted sbt project (`build.sbt`, `project/`, `src/`). Output: compiled classes and reports under `<project>/target/gatling`. |
| `galaxioteam/gatling-maven-builder` | Maven `3.9.9`, Gatling `3.13.5`, `gatling-maven-plugin` `4.16.3`, `galaxio-cli` `0.6.1` | `/home/nonroot/.m2` | `MAVEN_HOME`, `MAVEN_CONFIG`, `MAVEN_OPTS` | Input: mounted Maven project (`pom.xml`, `src/`). Output: compiled classes and reports under `<project>/target/gatling`. |
| `galaxioteam/gatling-gradle-builder` | Gradle `8.10.2`, Gatling `3.13.5`, `io.gatling.gradle` `3.13.5.4`, `galaxio-cli` `0.6.1` | `/home/nonroot/.gradle` | `GRADLE_HOME`, `GRADLE_USER_HOME`, `GRADLE_OPTS` | Input: mounted Gradle project (`build.gradle`, `settings.gradle`, `src/`). Output: compiled classes and reports under `<project>/build/reports/gatling`. |

For example, run a compile check in CI using the sbt builder directly:

```bash
docker run --rm \
  -v "$(pwd):/project" \
  -w /project \
  galaxioteam/gatling-sbt-builder:21-0.3.31 \
  sbt "Gatling / compile"
```

### Base JDK image

`galaxioteam/base-jdk` (`java.Dockerfile`) is the foundation for all Gatling
builder images. Use it when you need a stripped Debian Bookworm JDK image with
non-root defaults and `galaxio-cli`:

- **Base OS:** `debian:bookworm-slim` with `bash`, `ca-certificates`, and
  `curl`.
- **JDK:** Eclipse Temurin JDK (`17` or `21`), stripped of `lib/src.zip`,
  `demo`, and `man`, installed at `/opt/java/openjdk`.
- **CLI:** Checksum-verified `galaxio` binary at `/usr/local/bin/galaxio`.
- **Runtime defaults:** Non-root user `nonroot` (`65532:65532`), `TZ=UTC`,
  UTF-8 locale, and `JAVA_OPTS_COMMON` configured with
  `-Dconfig.override_with_env_vars=true -Dfile.encoding=UTF-8`.

```bash
docker pull galaxioteam/base-jdk:21-0.3.31
docker run --rm galaxioteam/base-jdk:21-0.3.31 java --version
```

### Debug images

`galaxioteam/gatling-{sbt,maven,gradle}-debug` (`gatling-debug.Dockerfile`)
extends the matching `gatling-*-runtime` image with `curl`, `git`, `jq`, `nc`
(`netcat`), and `ps` (`procps`). Use debug images only for ad-hoc inspection,
never for production runs.

Because debug images inherit `ENTRYPOINT ["/bin/bash", "-c"]` from the runtime
image, pass an interactive shell or inspection command as one argument:

```bash
docker run --rm -it \
  -v "$(pwd):/project" \
  -w /project \
  galaxioteam/gatling-maven-debug:21-0.3.31 \
  'exec /bin/bash'
```

## Run in Kubernetes

Every Gatling image runs as non-root UID and GID `65532` by default, which lets
you enforce strict Kubernetes Pod Security Standards (Restricted profile). We
recommend running load test pods with a read-only root filesystem, dropped
Linux capabilities, no privilege escalation, and the `RuntimeDefault` seccomp
profile.

### Hardened PodSpec example

The manifest below runs a derived or mounted Maven Gatling simulation under a
hardened `securityContext`. Because `readOnlyRootFilesystem: true` blocks
writes to the image's pre-warmed cache layer, the `initContainer` copies
`/home/nonroot/.m2` into a writable `emptyDir` volume before the main container
starts.

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: gatling-load-test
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
    - name: seed-maven-cache
      image: galaxioteam/gatling-maven-runtime:21-0.3.31
      command:
        - /bin/bash
        - -c
        - cp -a /home/nonroot/.m2/. /cache/m2/
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop:
            - ALL
      volumeMounts:
        - name: m2-cache
          mountPath: /cache/m2
  containers:
    - name: gatling
      image: galaxioteam/gatling-maven-runtime:21-0.3.31
      args:
        - >-
          cd /project &&
          mvn -q gatling:test
          -Dmaven.repo.local=/cache/m2/repository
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
        - name: var-tmp
          mountPath: /var/tmp
        - name: project-source
          mountPath: /project
          readOnly: true
        - name: project-target
          mountPath: /project/target
        - name: m2-cache
          mountPath: /cache/m2
  volumes:
    - name: tmp
      emptyDir: {}
    - name: var-tmp
      emptyDir: {}
    - name: project-source
      persistentVolumeClaim:
        claimName: gatling-project-source
        readOnly: true
    - name: project-target
      emptyDir: {}
    - name: m2-cache
      emptyDir: {}
```

### Writable paths for a read-only root filesystem

When you run a container with `readOnlyRootFilesystem: true` (or
`docker run --read-only`), the JVM and each build tool write to locations
outside `/tmp`. Mount writable `emptyDir` or `tmpfs` volumes for the paths that
match your build tool.

| Scope | Writable paths | Why the tool writes there |
| --- | --- | --- |
| All images | `/tmp`, `/var/tmp` | JVM `hsperfdata_*` files, `java.io.tmpdir` scratch data, and native library extraction. |
| sbt (`gatling-sbt-*`) | `/project/target`, `/project/project/target`, `/home/nonroot/.sbt`, `/home/nonroot/.cache/coursier/v1` (and `/home/nonroot/.ivy2` if Ivy is used) | Compiled classes, Gatling HTML reports, sbt metabuild zinc caches, boot lock files, and Coursier cache locks or downloads. |
| Maven (`gatling-maven-*`) | `/project/target`, `/home/nonroot/.m2` (optional if running offline with `-o` and all dependencies already cached) | Compiled test classes, Gatling HTML reports, and Maven resolver metadata or downloaded artifacts. |
| Gradle (`gatling-gradle-*`) | `/project/build`, `/project/.gradle`, `/home/nonroot/.gradle` | Compiled classes, Gatling reports, project-local Gradle metadata, and mandatory `GRADLE_USER_HOME` cache locks, journals, and native libraries. |

<!-- prettier-ignore -->
> [!IMPORTANT]
> Don't mount an empty `emptyDir` or `tmpfs` directly over
> `/home/nonroot/.sbt`, `/home/nonroot/.cache`, `/home/nonroot/.m2`, or
> `/home/nonroot/.gradle`. Mounting over those paths hides the pre-warmed
> caches baked into the image. Instead, copy the warmed directory into a
> writable volume in an `initContainer` (as shown in the PodSpec above) and
> point the tool at it (`SBT_OPTS`/`COURSIER_CACHE`, `-Dmaven.repo.local`, or
> `GRADLE_USER_HOME`), or mount the seeded volume back over the original path.

None of the Dockerfiles declare a `VOLUME` instruction. Declaring `VOLUME` in a
base image creates anonymous volumes for every derived image and CI job, so you
always control volume mounts explicitly at runtime.

## Agent sandbox images

The agent sandbox images stand apart from the Gatling image chain. They use
Ubuntu 24.04 (`nvcr.io/nvidia/base/ubuntu:24.04`, pinned by digest), support
both `linux/amd64` and `linux/arm64`, run as non-root user `65532:65532`, and
don't set `WORKDIR`, `ENTRYPOINT`, or `CMD`.

### Agent runner

`galaxioteam/galaxio-agent-runner` (`galaxio-agent-runner.Dockerfile`) is the
sandbox image for agent calls in the Galaxio SDLC. It contains no JDK and no
repository build tools.

- **Version-pinned tools in `/usr/local/bin`:** Claude Code (`2.1.326`), Codex
  (`0.169.0`, with `codex-code-mode-host` and `rg`), and `agy` (`1.5.20`), each
  verified by SHA-512 before extraction.
- **Base packages:** `ca-certificates`, `git` (`1:2.43.0*`), and `gh`
  (`2.45.0*`).

Build it locally for your host architecture (pushes nothing) as
`galaxioteam/galaxio-agent-runner:local` or a custom tag:

```bash
scripts/build-agent-runner.sh
```

To give agents additional tools, build a derived image from a released runner
tag and set it as `spec.sandbox.image` in your tenant's `tenant.yaml`. Keep the
pre-installed CLIs untouched and don't set `WORKDIR`; the engine runs the
sandbox as user `65532` and stops a call if a required tool is missing or has a
different version.

```dockerfile
FROM galaxioteam/galaxio-agent-runner:<version>
USER root
RUN apt-get update && apt-get install -y --no-install-recommends unzip && rm -rf /var/lib/apt/lists/*
USER nonroot:nonroot
```

### Agent builder

`galaxioteam/galaxio-agent-builder` (`galaxio-agent-builder.Dockerfile`)
extends `galaxio-agent-runner` with the base toolchains for Galaxio SDLC
repositories on `linux/amd64` and `linux/arm64`. Every tool is symlinked or
installed in `/usr/local/bin`, verified by its publisher's checksum before
extraction, and smoke-tested at its pinned version during the build.

| Ecosystem | Pinned tools |
| --- | --- |
| Java, Scala, Kotlin | Temurin JDK 25, sbt 1.13.1, Maven 3.9.16, Gradle 9.9.3 |
| Go | Go 1.27.4, golangci-lint 2.15.0 |
| TypeScript, JavaScript | Node.js 26.13.1 LTS (with `npm`, `npx`), TypeScript 7.0.2 (`tsc`), bun 1.4.5 (`bun`, `bunx`) |
| Python | uv 0.13.10 (`uv`, `uvx`), Python 3.15.2 (`python3`, `python`), ruff 0.17.6 |
| Shell | shellcheck 0.11.0, shfmt 3.14.1 |
| System build utilities | `build-essential` (`gcc`, `make`), `curl`, `jq`, `unzip`, `zip`, `xz-utils` |

`/usr/local/bin/java` is a wrapper script (`resources/agent-java.sh`). Inside
an OpenShell sandbox where the proxy CA certificate exists, the wrapper builds
a temporary copy of the JDK trust store with that authority, sets
`-Duser.home="$HOME"`, and sets `-Djava.net.preferIPv4Stack=true` through
`JDK_JAVA_OPTIONS` so dependency downloads and local servers (including the
Gradle daemon) work. Outside that sandbox, it runs `/opt/java/openjdk/bin/java`
directly.

The sandbox opens no package registry by default. Tenants allow the registries
their repositories need through `spec.sandbox.packages`, typically:

| Ecosystem | Registry hosts |
| --- | --- |
| sbt | `repo1.maven.org` |
| Maven, Gradle | `repo.maven.apache.org`; Gradle plugins and wrapper: `plugins.gradle.org`, `plugins-artifacts.gradle.org`, `services.gradle.org` |
| TypeScript, JavaScript | `registry.npmjs.org` |
| Go | `proxy.golang.org`, `sum.golang.org` |
| Python | `pypi.org`, `files.pythonhosted.org` |

Build the agent builder locally (pushes nothing) after building the runner:

```bash
scripts/build-agent-runner.sh
scripts/build-agent-builder.sh
```

Name the built image in `spec.sandbox.image`. Repositories that need another
JDK or additional tooling can derive their own image from
`galaxio-agent-runner`.

## Build images from source

Because each Gatling layer references its parent image by name and tag, build
the chain in order when working locally. The steps below build the Java 21
chain for sbt; replace `sbt` with `maven` or `gradle` for the other tools.

1. Build `galaxioteam/base-jdk`:

   ```bash
   docker build \
     --build-arg JAVA_VERSION=21 \
     -f java.Dockerfile \
     -t galaxioteam/base-jdk:21-local .
   ```

2. Build the tool-specific builder image:

   ```bash
   docker build \
     --build-arg JAVA_VERSION=21 \
     --build-arg BASE_VERSION=local \
     -f gatling-sbt-builder.Dockerfile \
     -t galaxioteam/gatling-sbt-builder:21-local .
   ```

3. Build the matching runtime image:

   ```bash
   docker build \
     --build-arg BUILDER_IMAGE=galaxioteam/gatling-sbt-builder \
     --build-arg BUILDER_VERSION=21-local \
     --build-arg BUILDER_TOOL=sbt \
     -f gatling-runtime.Dockerfile \
     -t galaxioteam/gatling-sbt-runtime:21-local .
   ```

4. Optional: Build the matching debug image:

   ```bash
   docker build \
     --build-arg RUNTIME_IMAGE=galaxioteam/gatling-sbt-runtime \
     --build-arg RUNTIME_VERSION=21-local \
     -f gatling-debug.Dockerfile \
     -t galaxioteam/gatling-sbt-debug:21-local .
   ```

5. Optional: Verify your local runtime image's non-root UID and build tool:

   ```bash
   docker run --rm galaxioteam/gatling-sbt-runtime:21-local 'id -u && sbt --version'
   ```

   To smoke-test a published tag from Docker Hub, run
   `tests/test_runtime_smoke.sh <image>:<tag>`.

<details>
<summary>Verify and override build arguments (including GALAXIO_CLI_CHECKSUM)</summary>

Both `java.Dockerfile` and `gatling-sbt-builder.Dockerfile` download
`galaxio-cli` and verify its SHA-256 checksum before extracting the binary. If
the checksum doesn't match the downloaded archive, the build fails at the
`sha256sum -c` step.

| Argument | Default | Applies to | Description |
| --- | --- | --- | --- |
| `JAVA_VERSION` | `21` | `java.Dockerfile`, `gatling-*-builder.Dockerfile` | Eclipse Temurin JDK major version (`17` or `21`). |
| `BASE_VERSION` | `latest` | `gatling-*-builder.Dockerfile` | Tag suffix of `galaxioteam/base-jdk:${JAVA_VERSION}-${BASE_VERSION}`. |
| `GALAXIO_CLI_VERSION` | `0.6.1` | `java.Dockerfile`, `gatling-sbt-builder.Dockerfile` | Version of `galaxio-cli` to download. |
| `GALAXIO_CLI_CHECKSUM` | `711075adfa5bd7fc188326ee4200177cfd13d997082ecc27b304e405ae035fea` | `java.Dockerfile`, `gatling-sbt-builder.Dockerfile` | SHA-256 checksum of `galaxio_<VERSION>_linux_amd64.tar.gz`. |
| `BUILDER_IMAGE`, `BUILDER_VERSION`, `BUILDER_TOOL` | `galaxioteam/gatling-sbt-builder`, `latest`, `sbt` | `gatling-runtime.Dockerfile` | Parent builder image reference and `BUILDER_TOOL` value (`sbt`, `maven`, or `gradle`). |
| `RUNTIME_IMAGE`, `RUNTIME_VERSION` | `galaxioteam/gatling-sbt-runtime`, `latest` | `gatling-debug.Dockerfile` | Parent runtime image reference. |

To override `GALAXIO_CLI_VERSION` and `GALAXIO_CLI_CHECKSUM`, follow these
steps:

1. Open the target release at
   `https://github.com/galax-io/galaxio-cli/releases/tag/v<VERSION>`.
2. Download `checksums.txt` from the release assets and copy the SHA-256 hash
   for `galaxio_<VERSION>_linux_amd64.tar.gz`.
3. Pass both build arguments when building `java.Dockerfile` and
   `gatling-sbt-builder.Dockerfile`:

   ```bash
   docker build \
     --build-arg GALAXIO_CLI_VERSION=0.6.1 \
     --build-arg GALAXIO_CLI_CHECKSUM=711075adfa5bd7fc188326ee4200177cfd13d997082ecc27b304e405ae035fea \
     -f gatling-sbt-builder.Dockerfile \
     -t galaxioteam/gatling-sbt-builder:21-local .
   ```

</details>

## Next steps

Explore the published artifacts and related Galaxio tools to integrate these
images into your load-testing workflow.

- Browse published tags, digests, and image sizes on
  [Galaxio on Docker Hub](https://hub.docker.com/u/galaxioteam).
- Review release notes and version tags on
  [GitHub Releases](https://github.com/galax-io/docker-images/releases).
- Generate new Gatling projects using
  [galax-io/galaxio-cli](https://github.com/galax-io/galaxio-cli).
