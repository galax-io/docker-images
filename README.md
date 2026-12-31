# docker-images

Container images for Galaxio Gatling load testing (sbt, Maven, Gradle), published to Docker Hub under [`galaxioteam`](https://hub.docker.com/u/galaxioteam).

> [!WARNING]
> **Deprecated Docker Hub repositories:** `galaxioteam/gatling-runtime` and `galaxioteam/gatling-debug` are legacy unscoped images (last updated at `v0.2.10` on 2026-05-24) and are no longer maintained. Use the per-tool images `galaxioteam/gatling-{sbt,maven,gradle}-runtime` and `galaxioteam/gatling-{sbt,maven,gradle}-debug` instead. See [Published image catalog](#published-image-catalog).

This document is structured into four sections by reader need:

- **[Reference](#reference)** — published image catalog, tags, architectures, builder inputs and outputs, runtime/debug contracts, and read-only root writable paths.
- **[How-to guides](#how-to-guides)** — task-oriented recipes for running Gatling simulations (sbt, Maven, Gradle), deploying a hardened Kubernetes `PodSpec`, inspecting containers, building images locally, and [testing an image](CONTRIBUTING.md#how-to-test-an-image).
- **[Security, verification, and supply chain](#security-verification-and-supply-chain)** — published-image guarantees, signature and attestation verification commands, and image size/layer budgets.
- **[Explanation](#explanation)** — image inheritance hierarchy, base OS selection, runtime wrapper design, and legacy repository deprecation.

---

## Reference

### Published image catalog

| Image | When to use | Tags | Architecture |
|---|---|---|---|
| `galaxioteam/base-jdk` | Base image for custom JVM tooling or local Gatling builder builds. | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-sbt-builder` | CI compile/build stage for Scala sbt Gatling projects (no custom entrypoint). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-maven-builder` | CI compile/build stage for Java/Kotlin/Scala Maven Gatling projects (no custom entrypoint). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-gradle-builder` | CI compile/build stage for Java/Kotlin/Scala Gradle Gatling projects (no custom entrypoint). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-sbt-runtime` | Running Scala sbt Gatling simulations via a shell command string (`ENTRYPOINT ["/bin/bash", "-c"]`). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-maven-runtime` | Running Maven Gatling simulations via a shell command string (`ENTRYPOINT ["/bin/bash", "-c"]`). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-gradle-runtime` | Running Gradle Gatling simulations via a shell command string (`ENTRYPOINT ["/bin/bash", "-c"]`). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-sbt-debug` | Ad-hoc inspection of sbt Gatling containers (`git`, `jq`, `nc`, `ps` added; `curl` from `base-jdk`). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-maven-debug` | Ad-hoc inspection of Maven Gatling containers (`git`, `jq`, `nc`, `ps` added; `curl` from `base-jdk`). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-gradle-debug` | Ad-hoc inspection of Gradle Gatling containers (`git`, `jq`, `nc`, `ps` added; `curl` from `base-jdk`). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |

### Tagging scheme

| Channel | Image group | Tags | Mutability | Example |
|---|---|---|---|---|
| Release | `base-jdk`, `gatling-{sbt,maven,gradle}-{builder,runtime,debug}` | `<java>-<version>`, `<java>-v<version>` | Immutable | `21-0.12.0`, `17-0.12.0` |

- Only immutable release tags (`<java>-<version>`, `<java>-v<version>`) are published to Docker Hub; each release publishes only the images that changed in that release.
- Supported `<java>` values for the Gatling image chain: `17`, `21`.
- No `latest` tag is published for any image in this repository.
- Image sizes and current release tags are listed on [Docker Hub (`galaxioteam`)](https://hub.docker.com/u/galaxioteam).

### Base JDK image (`galaxioteam/base-jdk`)

Defined in `java.Dockerfile`.

- **Base OS:** `debian:bookworm-slim`
- **JDK:** Eclipse Temurin JDK (`17` or `21`), stripped of `lib/src.zip`, `demo`, `man`, and `jmods`, installed at `/opt/java/openjdk`
- **Installed packages:** `bash`, `ca-certificates`, `curl`
- **Bundled CLI:** `galaxio` (`0.26.0`) at `/usr/local/bin/galaxio`, verified by SHA-256 checksum during build
- **User and workdir:** `nonroot:nonroot` (`65532:65532`), shell `/usr/sbin/nologin`, `WORKDIR /home/nonroot`
- **Default environment:**
  - `JAVA_HOME=/opt/java/openjdk`
  - `JAVA_OPTS_COMMON="-Dconfig.override_with_env_vars=true -Dfile.encoding=UTF-8"`
  - `LANG=C.UTF-8`, `LC_ALL=C.UTF-8`, `TZ=UTC`
  - `PATH=/opt/java/openjdk/bin:/usr/local/bin:/usr/bin:/bin`
- **Entrypoint / CMD:** inherits `debian:bookworm-slim` defaults (no custom `ENTRYPOINT`)

### Gatling builder images

All three builder images are built from `gatling-builder.Dockerfile` (requiring `BUILDER_TOOL=sbt|maven|gradle`, with no default), extend `${BASE_IMAGE}:${JAVA_VERSION}-${BASE_VERSION}` (default `BASE_IMAGE=galaxioteam/base-jdk`), run as `nonroot:nonroot` (`65532:65532`), set `WORKDIR /home/nonroot`, and define no custom `ENTRYPOINT`.

#### Inputs and outputs

| Image (`Dockerfile`) | Build-time inputs (`ARG` defaults) | Runtime inputs | Baked-in tools and warmed caches | Runtime outputs |
|---|---|---|---|---|
| `galaxioteam/gatling-sbt-builder` (`gatling-builder.Dockerfile`, `BUILDER_TOOL=sbt`) | `JAVA_VERSION=21`, `BASE_VERSION` (required), `SBT_VERSION=1.13.2`, `SCALA_VERSION=2.13.18`, `SCALA_CHECKSUM=1834d09fd5c78ec77e9a933ab76c724280a8ec9595a332a6112823787a9ac3e6`, `GATLING_VERSION=3.13.5`, `GATLING_SBT_VERSION=4.18.1`, `PICATINNY_VERSION=1.31.0`, `GALAXIO_CLI_VERSION=0.26.0`, `GALAXIO_CLI_CHECKSUM` | Mounted sbt project (`build.sbt`, `project/`, `src/`); optional `SBT_OPTS`, `GATLING_JAVA_OPTS`, `JAVA_OPTS_COMMON` | `sbt` `1.13.2` (`/usr/share/sbt`, `/usr/local/bin/sbt`), Scala `2.13.18` (`/usr/share/scala`, SHA-256 verified), `galaxio` `0.26.0`, `git`; `/usr/local/bin/sbt` is a wrapper over the launcher script; caches warmed in `/opt/sbt-cache` (linked from `/home/nonroot/.sbt` and `/home/nonroot/.cache`) (Gatling `3.13.5`, `gatling-test-framework` `3.13.5`, `gatling-sbt` `4.18.1`, `gatling-picatinny` `1.31.0`, Kafka/JDBC/AMQP plugins from `galax-io/templates-gatling` `v0.17.1`) | Compiled classes under `<project>/target/` and `<project>/project/target/`; Gatling reports under `<project>/target/gatling/` |
| `galaxioteam/gatling-maven-builder` (`gatling-builder.Dockerfile`, `BUILDER_TOOL=maven`) | `JAVA_VERSION=21`, `BASE_VERSION` (required), `MAVEN_VERSION=3.9.16`, `GATLING_VERSION=3.13.5` | Mounted Maven project (`pom.xml`, `src/test/`); optional `MAVEN_OPTS`, `JAVA_OPTS_COMMON` | Apache Maven `3.9.16` (`/usr/share/maven`), `galaxio` `0.26.0`; warmed `/home/nonroot/.m2` (`gatling-charts-highcharts` `3.13.5`, `gatling-maven-plugin` `4.16.3`) | Compiled classes under `<project>/target/`; Gatling reports under `<project>/target/gatling/` |
| `galaxioteam/gatling-gradle-builder` (`gatling-builder.Dockerfile`, `BUILDER_TOOL=gradle`) | `JAVA_VERSION=21`, `BASE_VERSION` (required), `GRADLE_VERSION=8.14.9`, `GATLING_VERSION=3.13.5` | Mounted Gradle project (`build.gradle`, `settings.gradle`, `src/gatling/`); optional `GRADLE_OPTS`, `JAVA_OPTS_COMMON` | Gradle `8.14.9` (`/opt/gradle`), `galaxio` `0.26.0`; warmed `/home/nonroot/.gradle` (`io.gatling.gradle` `3.13.5.4`, `gatling-charts-highcharts` `3.13.5`) | Compiled classes under `<project>/build/`; project state under `<project>/.gradle/`; Gatling reports under `<project>/build/reports/gatling/` |

#### Builder environment variables

| Image | Environment variables |
|---|---|
| `gatling-sbt-builder` | `HOME=/home/nonroot`, `SBT_HOME=/home/nonroot/.sbt`, `COURSIER_CACHE=/home/nonroot/.cache/coursier/v1`, `SCALA_HOME=/usr/share/scala`, `JAVA_OPTS_COMMON`, `SBT_OPTS` (`-Dconfig.override_with_env_vars=true -Dfile.encoding=UTF-8 -Dsbt.rootdir=true -Dsbt.ci=true -Dsbt.boot.directory=/home/nonroot/.sbt/boot -Dsbt.global.base=/home/nonroot/.sbt -Dcoursier.cache=/home/nonroot/.cache/coursier/v1`), `GATLING_JAVA_OPTS` (`-Dconfig.override_with_env_vars=true -Dfile.encoding=UTF-8 -XX:+HeapDumpOnOutOfMemoryError -XX:InitialRAMPercentage=50.0 -XX:MaxRAMPercentage=80.0 -XX:+UseG1GC`) |
| `gatling-maven-builder` | `HOME=/home/nonroot`, `MAVEN_HOME=/usr/share/maven`, `MAVEN_CONFIG=/home/nonroot/.m2`, `MAVEN_OPTS="-Djava.awt.headless=true -Dfile.encoding=UTF-8"` |
| `gatling-gradle-builder` | `HOME=/home/nonroot`, `GRADLE_HOME=/opt/gradle`, `GRADLE_USER_HOME=/home/nonroot/.gradle`, `GRADLE_OPTS="-Djava.awt.headless=true -Dfile.encoding=UTF-8"` |

#### `galaxio-cli` build arguments (`java.Dockerfile`, `gatling-builder.Dockerfile`)

| Argument | Default | Description |
|---|---|---|
| `GALAXIO_CLI_VERSION` | `0.26.0` | Release version of `galaxio-cli` to download. |
| `GALAXIO_CLI_CHECKSUM` | `7414344b5b79f894ef9544da1939aebdf4500c4b3ceb5c986d8058108c5206a6` | SHA-256 digest of `galaxio_<VERSION>_linux_amd64.tar.gz` verified by `sha256sum -c` before extraction. |
| `GALAXIO_CLI_CHECKSUM_ARM64` | `d31b4c81c44f009f81bbc514843c3ace9a98c7cea8282e0202ca3dd1e5962a41` | The same for `galaxio_<VERSION>_linux_arm64.tar.gz`. |

### Gatling runtime and debug images

#### Runtime images (`gatling-{sbt,maven,gradle}-runtime`)

Built from `gatling-runtime.Dockerfile` as a pass-through wrapper on top of the matching `gatling-{sbt,maven,gradle}-builder` image.

- **Build arguments:** `BUILDER_IMAGE` (default `galaxioteam/gatling-sbt-builder`), `BUILDER_TOOL` (default `sbt`), `BUILDER_VERSION` (required)
- **Added environment:** `BUILDER_TOOL=${BUILDER_TOOL}`
- **Inherited state:** JDK, build tool, `galaxio` CLI, warmed caches, `WORKDIR /home/nonroot`, `USER nonroot:nonroot` (`65532:65532`)
- **Entrypoint:** `["/bin/bash", "-c"]` — pass the shell command as a single string argument
- **Default `CMD`:** prints a usage hint only; no simulation project is bundled in the image

#### Debug images (`gatling-{sbt,maven,gradle}-debug`)

Built from `gatling-debug.Dockerfile` on top of the matching `gatling-{sbt,maven,gradle}-runtime` image.

- **Build arguments:** `RUNTIME_IMAGE` (default `galaxioteam/gatling-sbt-runtime`), `RUNTIME_VERSION` (required)
- **Added utilities:** `git`, `jq`, `nc` (`netcat` symlink), `ps` (`procps`) copied with their shared libraries (`curl` is already in `base-jdk`; `git` is already in the sbt images)
- **Inherited state:** identical `ENTRYPOINT ["/bin/bash", "-c"]`, `CMD`, `USER nonroot:nonroot` (`65532:65532`), and warmed caches from the parent runtime image

### Writable paths for read-only root filesystems

When running any Gatling image with `--read-only` (Docker) or `readOnlyRootFilesystem: true` (Kubernetes), the container user (`65532:65532`) requires writable mounts at the paths below.

| Scope | Path | Written by | Pre-warmed cache note |
|---|---|---|---|
| All Gatling images | `/tmp` | JVM (`hsperfdata_*`, `java.io.tmpdir`), native libraries, build temp files | Empty at startup. In Docker, `--tmpfs /tmp` defaults to `noexec`, which breaks extracted native libraries (Netty `netty_tcnative`, Jansi, Gradle native); use `--tmpfs /tmp:rw,exec`. Kubernetes `emptyDir` allows `exec` by default. |
| sbt (`gatling-sbt-*`) | `<project>/target`, `<project>/project/target` | Compiled classes, Zinc incremental cache, Gatling reports (`target/gatling`) | Mount writable project volume or dedicated output volumes. |
| sbt (`gatling-sbt-*`) | `/home/nonroot/.sbt`, `/home/nonroot/.cache/coursier/v1` | `sbt.boot.lock`, sbt global state, Coursier lock files and new artifact downloads | Links into `/opt/sbt-cache`, which holds the pre-warmed caches; mounting an empty volume directly hides them. Seed an `emptyDir` from the image via an init container, or leave the caches read-only and give `sbt` a writable `HOME` (see below). |
| Maven (`gatling-maven-*`) | `<project>/target` | Compiled classes, Gatling reports (`target/gatling`) | Mount writable project volume or dedicated output volume. |
| Maven (`gatling-maven-*`) | `/home/nonroot/.m2` | Artifact downloads and metadata when dependencies are not already warmed | Contains pre-warmed `.m2` repo. Read-only works with `mvn -o` when all dependencies are cached; otherwise seed an `emptyDir` or set `-Dmaven.repo.local=<writable-path>`. |
| Gradle (`gatling-gradle-*`) | `<project>/build`, `<project>/.gradle` | Compiled classes, project-level Gradle cache, Gatling reports (`build/reports/gatling`) | Mount writable project volume or dedicated output volumes. |
| Gradle (`gatling-gradle-*`) | `/home/nonroot/.gradle` | Lock files, `caches/`, `native/`, and runtime metadata (written even with `--no-daemon`) | Contains pre-warmed Gradle cache; mounting an empty volume directly hides it. Seed an `emptyDir` from the image via an init container or set `GRADLE_USER_HOME` to a writable volume. |

---

#### Sandboxes that close `/home`

`/home/nonroot`, the working directory of the sbt images, has mode `1777`: a sandbox that runs the image under its own UID needs to write there, and the sticky bit keeps that user from removing the files of `65532`.

The warmed sbt caches are in `/opt/sbt-cache`; `/home/nonroot/.sbt` and `/home/nonroot/.cache` link to them. `sbt` in these images is a wrapper over the sbt launcher script. It changes nothing while the cache can be written. When it cannot and `HOME` can (a read-only root filesystem, or a sandbox that allows `/opt` but not `/home`), the wrapper copies the caches into `HOME` once, about 400 MB, and points sbt at the copy. It does not need the image's environment variables, so it also works where a sandbox drops them.

```bash
docker run --rm --read-only --tmpfs /tmp:rw,exec --env HOME=/tmp galaxioteam/gatling-sbt-builder:<java>-<version> sbt --version
```

Where the environment variables are kept, as with `docker run` and Kubernetes, the image's `SBT_OPTS` overrides the paths the wrapper sets, and compiling or running a simulation then fails with `failed to create lock file /home/nonroot/.sbt/boot/sbt.boot.lock`. Clear the variable, which also drops the other flags it holds:

```bash
docker run --rm --read-only --tmpfs /tmp:rw,exec --env HOME=/tmp --env SBT_OPTS= -v "$(pwd):/project" galaxioteam/gatling-sbt-runtime:21-0.12.0 'cd /project && sbt "Gatling / compile"'
```

## How-to guides

### How to run a Gatling simulation with sbt, Maven, or Gradle

Pin an immutable `<java>-<version>` release tag (such as `21-0.12.0`) in CI and production. Because runtime images use `ENTRYPOINT ["/bin/bash", "-c"]`, pass the entire shell command as a single quoted string—do not prefix it with `-c` or `bash -c`.

Ensure the mounted project directory (or its output directory) is writable by UID/GID `65532`.

#### Run an sbt project

```bash
docker pull galaxioteam/gatling-sbt-runtime:21-0.12.0

docker run --rm \
  -v "$(pwd):/project" \
  galaxioteam/gatling-sbt-runtime:21-0.12.0 \
  'cd /project && sbt "Gatling / testOnly computerdatabase.BasicSimulation"'
```

The image does not carry `kafka-streams`. A Kafka project created from `templates-gatling` before `0.16.10` declares it without using it: to run such a project without network access, delete the `"org.apache.kafka" % "kafka-streams"` line from its `project/Dependencies.scala`. With network access sbt downloads it.

#### Run a Maven project

```bash
docker pull galaxioteam/gatling-maven-runtime:21-0.12.0

docker run --rm \
  -v "$(pwd):/project" \
  galaxioteam/gatling-maven-runtime:21-0.12.0 \
  'cd /project && mvn -q gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation'
```

#### Run a Gradle project

```bash
docker pull galaxioteam/gatling-gradle-runtime:21-0.12.0

docker run --rm \
  -v "$(pwd):/project" \
  galaxioteam/gatling-gradle-runtime:21-0.12.0 \
  'cd /project && gradle --no-daemon gatlingRun -Dgatling.simulationClass=computerdatabase.BasicSimulation'
```

#### Package a standalone simulation image

To run without host bind mounts, derive an image from the matching runtime image and copy your project owned by `65532:65532`:

```dockerfile
FROM galaxioteam/gatling-maven-runtime:21-0.12.0
WORKDIR /home/nonroot/project
COPY --chown=65532:65532 . /home/nonroot/project
CMD ["mvn -q gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation"]
```

Build and run it:

```bash
docker build -t my-load-tests:local .
docker run --rm my-load-tests:local
```

#### Run commands directly in a builder image

Builder images (`galaxioteam/gatling-{sbt,maven,gradle}-builder`) define no custom `ENTRYPOINT`, so pass the build tool command directly as arguments:

```bash
docker run --rm \
  -v "$(pwd):/project" \
  -w /project \
  galaxioteam/gatling-sbt-builder:21-0.12.0 \
  sbt "Gatling / compile"
```

### How to run Gatling in Kubernetes with a hardened `PodSpec`

The manifest below runs `galaxioteam/gatling-sbt-runtime:21-0.12.0` as non-root UID `65532`, with a read-only root filesystem, all Linux capabilities dropped, privilege escalation disabled, and the `RuntimeDefault` seccomp profile. An init container copies the image's pre-warmed sbt and Coursier caches into writable `emptyDir` volumes so they stay available under `readOnlyRootFilesystem: true`.

For Maven or Gradle cache and build output paths, see [Writable paths for read-only root filesystems](#writable-paths-for-read-only-root-filesystems).

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: gatling-sbt-run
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
    - name: seed-caches
      image: galaxioteam/gatling-sbt-runtime:21-0.12.0
      args:
        - "cp -a /home/nonroot/.sbt/. /seed/sbt/ && cp -a /home/nonroot/.cache/. /seed/cache/"
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop:
            - ALL
      volumeMounts:
        - name: sbt-home
          mountPath: /seed/sbt
        - name: coursier-cache
          mountPath: /seed/cache
  containers:
    - name: gatling
      image: galaxioteam/gatling-sbt-runtime:21-0.12.0
      args:
        - 'cd /project && sbt "Gatling / testOnly computerdatabase.BasicSimulation"'
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop:
            - ALL
      volumeMounts:
        - name: tmp
          mountPath: /tmp
        - name: sbt-home
          mountPath: /home/nonroot/.sbt
        - name: coursier-cache
          mountPath: /home/nonroot/.cache
        - name: project
          mountPath: /project
          readOnly: true
        - name: project-target
          mountPath: /project/target
        - name: project-meta-target
          mountPath: /project/project/target
  volumes:
    - name: tmp
      emptyDir: {}
    - name: sbt-home
      emptyDir: {}
    - name: coursier-cache
      emptyDir: {}
    - name: project-target
      emptyDir: {}
    - name: project-meta-target
      emptyDir: {}
    - name: project
      persistentVolumeClaim:
        claimName: gatling-project-pvc
```

For Maven (`galaxioteam/gatling-maven-runtime`), seed `/home/nonroot/.m2` only if the run downloads artifacts outside the warmed cache (or pass `-o` for offline execution) and mount a writable volume at `/project/target`. For Gradle (`galaxioteam/gatling-gradle-runtime`), seed `/home/nonroot/.gradle` and mount writable volumes at `/project/build` and `/project/.gradle`.

### How to inspect a Gatling container using a debug image

Swap `gatling-<tool>-runtime` for the matching `gatling-<tool>-debug` image when you need `curl`, `git`, `jq`, `nc` (`netcat`), or `ps` inside the container:

```bash
docker run --rm -it \
  -v "$(pwd):/project" \
  galaxioteam/gatling-maven-debug:21-0.12.0 \
  'cd /project && curl -fsSI https://example.com && exec bash'
```

### How to build Gatling images locally

Build the chain in order, matching `JAVA_VERSION` and `BASE_VERSION` across dependent images (see [Gatling builder images](#gatling-builder-images) and [Gatling runtime and debug images](#gatling-runtime-and-debug-images) for all build arguments). All images (`base-jdk` and the `gatling-{sbt,maven,gradle}-*` chains) are built and published for `linux/amd64` and `linux/arm64`. The commands below build for `linux/amd64`; pass `--platform linux/arm64` to build for arm64.

1. Build `base-jdk`:

   ```bash
   docker build \
     --platform linux/amd64 \
     -f java.Dockerfile \
     --build-arg JAVA_VERSION=21 \
     -t galaxioteam/base-jdk:21-local .
   ```

2. Build a builder image (example for `sbt`; substitute `BUILDER_TOOL=maven` with `gatling-maven-builder` or `BUILDER_TOOL=gradle` with `gatling-gradle-builder` for other tools):

   ```bash
   docker build \
     --platform linux/amd64 \
     -f gatling-builder.Dockerfile \
     --build-arg BUILDER_TOOL=sbt \
     --build-arg JAVA_VERSION=21 \
     --build-arg BASE_VERSION=local \
     -t galaxioteam/gatling-sbt-builder:21-local .
   ```

3. Build the matching runtime image:

   ```bash
   docker build \
     --platform linux/amd64 \
     -f gatling-runtime.Dockerfile \
     --build-arg BUILDER_IMAGE=galaxioteam/gatling-sbt-builder \
     --build-arg BUILDER_TOOL=sbt \
     --build-arg BUILDER_VERSION=21-local \
     -t galaxioteam/gatling-sbt-runtime:21-local .
   ```

4. Build the matching debug image:

   ```bash
   docker build \
     --platform linux/amd64 \
     -f gatling-debug.Dockerfile \
     --build-arg RUNTIME_IMAGE=galaxioteam/gatling-sbt-runtime \
     --build-arg RUNTIME_VERSION=21-local \
     -t galaxioteam/gatling-sbt-debug:21-local .
   ```

#### Override `GALAXIO_CLI_VERSION` with checksum verification

1. Open the release page `https://github.com/galax-io/galaxio-cli/releases/tag/v<VERSION>`.
2. Download `checksums.txt` and copy the SHA-256 hash for `galaxio_<VERSION>_linux_amd64.tar.gz`.
3. Pass both `GALAXIO_CLI_VERSION` and `GALAXIO_CLI_CHECKSUM` to `java.Dockerfile` (which supplies `/usr/local/bin/galaxio` to `base-jdk` and derived images) and `gatling-builder.Dockerfile` (which uses it during the sbt warmup stage; an arm64 build takes `GALAXIO_CLI_CHECKSUM_ARM64` instead; a mismatch aborts the build at `sha256sum -c` before extraction):

   ```bash
   docker build \
     --platform linux/amd64 \
     --build-arg BUILDER_TOOL=sbt \
     --build-arg JAVA_VERSION=21 \
     --build-arg BASE_VERSION=local \
     --build-arg GALAXIO_CLI_VERSION=0.26.0 \
     --build-arg GALAXIO_CLI_CHECKSUM=7414344b5b79f894ef9544da1939aebdf4500c4b3ceb5c986d8058108c5206a6 \
     -f gatling-builder.Dockerfile \
     -t galaxioteam/gatling-sbt-builder:21-local .
   ```

---

## Security, verification, and supply chain

Every published image is built with pinned, digest-verified inputs, verified as non-root UID `65532` (both OCI `config.User` and runtime `id -u`), checked against compressed size and layer budgets, and scanned with Trivy (`CRITICAL,HIGH`, excluding unfixed vulnerabilities and active expiring exceptions) before any release tag is pushed to Docker Hub. The latest published immutable tag (`<java>-<X.Y.Z>`) of each image is re-scanned weekly with Trivy, with results uploaded to GitHub Security.

Each published digest is keyless-signed with `cosign` (GitHub Actions OIDC), attested with an SPDX JSON SBOM, and attested with SLSA build provenance (starting with `v0.8.0`). For a multi-arch image the SBOM on the tag describes `linux/amd64`; the SBOM of `linux/arm64` is attested on that platform's manifest digest. Each image carries `org.opencontainers.image.source`, `org.opencontainers.image.revision`, and `org.opencontainers.image.created` labels.

### Verify a published image

Replace `<image>:<tag>` with a published release tag from `v0.8.0` or later (for example `galaxioteam/gatling-maven-runtime:21-0.12.0`):

```bash
# 1. Verify keyless cosign signature
cosign verify \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  --certificate-identity-regexp "^https://github.com/galax-io/docker-images/\.github/workflows/" \
  <image>:<tag>

# 2. Verify SPDX SBOM attestation
cosign verify-attestation \
  --type spdxjson \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  --certificate-identity-regexp "^https://github.com/galax-io/docker-images/\.github/workflows/" \
  <image>:<tag>

# 3. Verify SLSA build provenance
gh attestation verify "oci://<image>:<tag>" --owner galax-io
```

The second command reads the SBOM of `linux/amd64`. To verify the SBOM of `linux/arm64`, pass the digest of that platform's manifest instead of the tag:

```bash
ARM64=$(docker buildx imagetools inspect --raw <image>:<tag> \
  | jq -r '.manifests[] | select(.platform.architecture == "arm64") | .digest')

cosign verify-attestation \
  --type spdxjson \
  --certificate-oidc-issuer "https://token.actions.githubusercontent.com" \
  --certificate-identity-regexp "^https://github.com/galax-io/docker-images/\.github/workflows/" \
  <image>@$ARM64
```

### Image size and layer budgets

Maximum compressed OCI layer sum (in MiB, rounded) and maximum OCI layer count enforced for each image role before publication:

| Image role | Max compressed size (MiB) | Max layers |
|---|---:|---:|
| `base-jdk` | 125 | 12 |
| `gatling-maven-builder` | 190 | 20 |
| `gatling-maven-runtime` | 190 | 22 |
| `gatling-maven-debug` | 215 | 26 |
| `gatling-gradle-builder` | 325 | 20 |
| `gatling-gradle-runtime` | 325 | 22 |
| `gatling-gradle-debug` | 350 | 26 |
| `gatling-sbt-builder` | 425 | 22 |
| `gatling-sbt-runtime` | 425 | 24 |
| `gatling-sbt-debug` | 450 | 28 |

---

## Explanation

### Image inheritance hierarchy

Every Gatling image in this repository follows one linear chain starting from `debian:bookworm-slim`:

```text
debian:bookworm-slim
└── galaxioteam/base-jdk                  (java.Dockerfile, Java 17 & 21)
    ├── galaxioteam/gatling-sbt-builder    → galaxioteam/gatling-sbt-runtime    → galaxioteam/gatling-sbt-debug
    ├── galaxioteam/gatling-maven-builder  → galaxioteam/gatling-maven-runtime  → galaxioteam/gatling-maven-debug
    └── galaxioteam/gatling-gradle-builder → galaxioteam/gatling-gradle-runtime → galaxioteam/gatling-gradle-debug
```

`galaxioteam/galaxio` (the image of [galax-io/galaxio-cli](https://github.com/galax-io/galaxio-cli)) is not a parent of any image in this repository; `java.Dockerfile` installs only the verified `galaxio` binary directly onto `debian:bookworm-slim`.

### Why Gatling images use Debian `bookworm-slim` instead of distroless

This repository does not build distroless or minimal-userspace images. The `sbt`, `mvn`, and `gradle` launcher scripts rely on `bash` and POSIX coreutils (`uname`, `dirname`, `basename`, and related utilities) that distroless images omit. Starting from `debian:bookworm-slim`, copying a stripped Eclipse Temurin JDK, and running as unprivileged user `65532:65532` keeps the attack surface narrow while preserving full compatibility with JVM build tools.

### Why runtime images are thin wrappers over builder images

`gatling-runtime.Dockerfile` is a pass-through layer over `gatling-{sbt,maven,gradle}-builder`. Rather than duplicating build-tool installation or dependency warmup, each runtime image inherits its parent builder's warmed caches (Coursier/`.sbt`, `.m2`, or `.gradle`) and adds only `ENV BUILDER_TOOL`, `ENTRYPOINT ["/bin/bash", "-c"]`, and a usage-hint `CMD`.

Splitting the chain into **builder**, **runtime**, and **debug** lets consumers separate concerns:

- **Builder** images have no custom entrypoint and fit CI pipelines or multi-stage Dockerfiles that invoke `sbt`, `mvn`, or `gradle` directly.
- **Runtime** images provide a uniform shell-command entrypoint for standalone containers and Kubernetes Jobs/Pods without shipping diagnostic binaries.
- **Debug** images layer `git`, `jq`, `nc`, and `ps` on top of the exact runtime image (`curl` is already in `base-jdk`) so inspection environments match production dependencies without inflating runtime images.

### Why the unscoped `gatling-runtime` and `gatling-debug` repositories were replaced

Earlier releases published single unscoped repositories (`galaxioteam/gatling-runtime` and `galaxioteam/gatling-debug`, last updated at `v0.2.10` on 2026-05-24). Splitting them into `gatling-{sbt,maven,gradle}-{builder,runtime,debug}` isolates each build tool's binaries and warmed caches so sbt, Maven, and Gradle users pull only the toolchain they use.
