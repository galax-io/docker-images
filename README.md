# docker-images

Container images for Galaxio Gatling load testing (sbt, Maven, Gradle) and Galaxio SDLC agent sandboxes, published to Docker Hub under [`galaxioteam`](https://hub.docker.com/u/galaxioteam).

> [!WARNING]
> **Deprecated Docker Hub repositories:** `galaxioteam/gatling-runtime` and `galaxioteam/gatling-debug` are legacy unscoped images (last updated at `v0.2.10` on 2026-05-24) and are no longer maintained. Use the per-tool images `galaxioteam/gatling-{sbt,maven,gradle}-runtime` and `galaxioteam/gatling-{sbt,maven,gradle}-debug` instead. See [Published image catalog](#published-image-catalog).

This document is structured into three sections by reader need:

- **[Reference](#reference)** — published image catalog, tags, architectures, builder inputs and outputs, runtime/debug contracts, read-only root writable paths, and agent sandbox specifications.
- **[How-to guides](#how-to-guides)** — task-oriented recipes for running Gatling simulations (sbt, Maven, Gradle), deploying a hardened Kubernetes `PodSpec`, inspecting containers, and building images locally.
- **[Explanation](#explanation)** — image inheritance hierarchy, base OS selection, runtime wrapper design, legacy repository deprecation, and OpenShell proxy handling.

---

## Reference

### Published image catalog

| Image | When to use | Tags | Architecture |
|---|---|---|---|
| `galaxioteam/base-jdk` | Base image for custom JVM tooling or local Gatling builder builds. | `<java>-<version>`, `<java>-v<version>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-builder` | CI compile/build stage for Scala sbt Gatling projects (no custom entrypoint). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64` |
| `galaxioteam/gatling-maven-builder` | CI compile/build stage for Java/Kotlin/Scala Maven Gatling projects (no custom entrypoint). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-builder` | CI compile/build stage for Java/Kotlin/Scala Gradle Gatling projects (no custom entrypoint). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-runtime` | Running Scala sbt Gatling simulations via a shell command string (`ENTRYPOINT ["/bin/bash", "-c"]`). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64` |
| `galaxioteam/gatling-maven-runtime` | Running Maven Gatling simulations via a shell command string (`ENTRYPOINT ["/bin/bash", "-c"]`). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-runtime` | Running Gradle Gatling simulations via a shell command string (`ENTRYPOINT ["/bin/bash", "-c"]`). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64` |
| `galaxioteam/gatling-sbt-debug` | Ad-hoc inspection of sbt Gatling containers (`curl`, `git`, `jq`, `nc`, `ps` added). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64` |
| `galaxioteam/gatling-maven-debug` | Ad-hoc inspection of Maven Gatling containers (`curl`, `git`, `jq`, `nc`, `ps` added). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64` |
| `galaxioteam/gatling-gradle-debug` | Ad-hoc inspection of Gradle Gatling containers (`curl`, `git`, `jq`, `nc`, `ps` added). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64` |
| `galaxioteam/galaxio-agent-runner` | Sandbox base image for Galaxio SDLC agent calls (`git`, `gh`, Claude Code, Codex, `agy`). | `<version>`, `v<version>` (multi-arch index of `<version>-amd64`, `<version>-arm64`) | `linux/amd64`, `linux/arm64` |
| `galaxioteam/galaxio-agent-builder` | Local build only (not published to Docker Hub). Agent runner plus Java, Go, TypeScript, Python, and shell toolchains. | Local tag (default `local`) | `linux/amd64`, `linux/arm64` |

### Tagging scheme

| Channel | Image group | Tags | Mutability | Example |
|---|---|---|---|---|
| Release | `base-jdk`, `gatling-{sbt,maven,gradle}-{builder,runtime,debug}` | `<java>-<version>`, `<java>-v<version>` | Immutable | `21-0.3.31`, `21-v0.3.31`, `17-0.3.31` |
| Release | `galaxio-agent-runner` | `<version>`, `v<version>` (plus per-arch `<version>-amd64`, `<version>-arm64`) | Immutable | `0.4.0`, `v0.4.0` |

- Pull requests and plain pushes to `main` build and test changed images locally and publish nothing to Docker Hub. Only pushed `v*` tags publish changed images.

- Supported `<java>` values for the Gatling image chain: `17`, `21`.
- No `latest` tag is published for any image in this repository.
- Image sizes and current release tags are listed on [Docker Hub (`galaxioteam`)](https://hub.docker.com/u/galaxioteam).

### Base JDK image (`galaxioteam/base-jdk`)

Defined in `java.Dockerfile`.

- **Base OS:** `debian:bookworm-slim`
- **JDK:** Eclipse Temurin JDK (`17` or `21`), stripped of `lib/src.zip`, `demo`, `man`, and `jmods`, installed at `/opt/java/openjdk`
- **Installed packages:** `bash`, `ca-certificates`, `curl`
- **Bundled CLI:** `galaxio` (`0.21.0`) at `/usr/local/bin/galaxio`, verified by SHA-256 checksum during build
- **User and workdir:** `nonroot:nonroot` (`65532:65532`), shell `/usr/sbin/nologin`, `WORKDIR /home/nonroot`
- **Default environment:**
  - `JAVA_HOME=/opt/java/openjdk`
  - `JAVA_OPTS_COMMON="-Dconfig.override_with_env_vars=true -Dfile.encoding=UTF-8"`
  - `LANG=C.UTF-8`, `LC_ALL=C.UTF-8`, `TZ=UTC`
  - `PATH=/opt/java/openjdk/bin:/usr/local/bin:/usr/bin:/bin`
- **Entrypoint / CMD:** inherits `debian:bookworm-slim` defaults (no custom `ENTRYPOINT`)

### Gatling builder images

All three builder images extend `galaxioteam/base-jdk:${JAVA_VERSION}-${BASE_VERSION}`, run as `nonroot:nonroot` (`65532:65532`), set `WORKDIR /home/nonroot`, and define no custom `ENTRYPOINT`.

#### Inputs and outputs

| Image (`Dockerfile`) | Build-time inputs (`ARG` defaults) | Runtime inputs | Baked-in tools and warmed caches | Runtime outputs |
|---|---|---|---|---|
| `galaxioteam/gatling-sbt-builder` (`gatling-sbt-builder.Dockerfile`) | `JAVA_VERSION=21`, `BASE_VERSION` (required), `SBT_VERSION=1.13.2`, `GATLING_VERSION=3.13.5`, `GATLING_SBT_VERSION=4.18.1`, `PICATINNY_VERSION=1.31.0`, `GALAXIO_CLI_VERSION=0.21.0`, `GALAXIO_CLI_CHECKSUM` | Mounted sbt project (`build.sbt`, `project/`, `src/`); optional `SBT_OPTS`, `GATLING_JAVA_OPTS`, `JAVA_OPTS_COMMON` | `sbt` `1.13.2` (`/usr/share/sbt`, `/usr/local/bin/sbt`), Scala `2.13` (`/usr/share/scala`), `galaxio` `0.21.0`; warmed `/home/nonroot/.sbt` and `/home/nonroot/.cache/coursier/v1` (Gatling `3.13.5`, `gatling-sbt` `4.18.1`, `gatling-picatinny` `1.31.0`, Kafka/JDBC/AMQP template plugins) | Compiled classes under `<project>/target/` and `<project>/project/target/`; Gatling reports under `<project>/target/gatling/` |
| `galaxioteam/gatling-maven-builder` (`gatling-maven-builder.Dockerfile`) | `JAVA_VERSION=21`, `BASE_VERSION` (required), `MAVEN_VERSION=3.9.16`, `GATLING_VERSION=3.13.5` | Mounted Maven project (`pom.xml`, `src/test/`); optional `MAVEN_OPTS`, `JAVA_OPTS_COMMON` | Apache Maven `3.9.16` (`/usr/share/maven`), `galaxio` `0.21.0`; warmed `/home/nonroot/.m2` (`gatling-charts-highcharts` `3.13.5`, `gatling-maven-plugin` `4.16.3`) | Compiled classes under `<project>/target/`; Gatling reports under `<project>/target/gatling/` |
| `galaxioteam/gatling-gradle-builder` (`gatling-gradle-builder.Dockerfile`) | `JAVA_VERSION=21`, `BASE_VERSION` (required), `GRADLE_VERSION=8.14.9`, `GATLING_VERSION=3.13.5` | Mounted Gradle project (`build.gradle`, `settings.gradle`, `src/gatling/`); optional `GRADLE_OPTS`, `JAVA_OPTS_COMMON` | Gradle `8.14.9` (`/opt/gradle`), `galaxio` `0.21.0`; warmed `/home/nonroot/.gradle` (`io.gatling.gradle` `3.13.5.4`, `gatling-charts-highcharts` `3.13.5`) | Compiled classes under `<project>/build/`; project state under `<project>/.gradle/`; Gatling reports under `<project>/build/reports/gatling/` |

#### Builder environment variables

| Image | Environment variables |
|---|---|
| `gatling-sbt-builder` | `HOME=/home/nonroot`, `SBT_HOME=/home/nonroot/.sbt`, `COURSIER_CACHE=/home/nonroot/.cache/coursier/v1`, `SCALA_HOME=/usr/share/scala`, `JAVA_OPTS_COMMON`, `SBT_OPTS` (`-Dconfig.override_with_env_vars=true -Dfile.encoding=UTF-8 -Dsbt.rootdir=true -Dsbt.ci=true -Dsbt.boot.directory=/home/nonroot/.sbt/boot -Dsbt.global.base=/home/nonroot/.sbt -Dcoursier.cache=/home/nonroot/.cache/coursier/v1`), `GATLING_JAVA_OPTS` (`-Dconfig.override_with_env_vars=true -Dfile.encoding=UTF-8 -XX:+HeapDumpOnOutOfMemoryError -XX:InitialRAMPercentage=50.0 -XX:MaxRAMPercentage=80.0 -XX:+UseG1GC`) |
| `gatling-maven-builder` | `HOME=/home/nonroot`, `MAVEN_HOME=/usr/share/maven`, `MAVEN_CONFIG=/home/nonroot/.m2`, `MAVEN_OPTS="-Djava.awt.headless=true -Dfile.encoding=UTF-8"` |
| `gatling-gradle-builder` | `HOME=/home/nonroot`, `GRADLE_HOME=/opt/gradle`, `GRADLE_USER_HOME=/home/nonroot/.gradle`, `GRADLE_OPTS="-Djava.awt.headless=true -Dfile.encoding=UTF-8"` |

#### `galaxio-cli` build arguments (`java.Dockerfile`, `gatling-sbt-builder.Dockerfile`)

| Argument | Default | Description |
|---|---|---|
| `GALAXIO_CLI_VERSION` | `0.21.0` | Release version of `galaxio-cli` to download. |
| `GALAXIO_CLI_CHECKSUM` | `f0b88607b32e516bc87f77a3d6b1cfca2798b10e99fb5e704f94e35f1392b6b5` | SHA-256 digest of `galaxio_<VERSION>_linux_amd64.tar.gz` verified by `sha256sum -c` before extraction. |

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
- **Added utilities:** `curl`, `git`, `jq`, `nc` (`netcat` symlink), `ps` (`procps`) copied with their `x86_64-linux-gnu` shared libraries
- **Inherited state:** identical `ENTRYPOINT ["/bin/bash", "-c"]`, `CMD`, `USER nonroot:nonroot` (`65532:65532`), and warmed caches from the parent runtime image

### Writable paths for read-only root filesystems

When running any Gatling image with `--read-only` (Docker) or `readOnlyRootFilesystem: true` (Kubernetes), the container user (`65532:65532`) requires writable mounts at the paths below.

| Scope | Path | Written by | Pre-warmed cache note |
|---|---|---|---|
| All Gatling images | `/tmp` | JVM (`hsperfdata_*`, `java.io.tmpdir`), native libraries, build temp files | Empty at startup. In Docker, `--tmpfs /tmp` defaults to `noexec`, which breaks extracted native libraries (Netty `netty_tcnative`, Jansi, Gradle native); use `--tmpfs /tmp:rw,exec`. Kubernetes `emptyDir` allows `exec` by default. |
| sbt (`gatling-sbt-*`) | `<project>/target`, `<project>/project/target` | Compiled classes, Zinc incremental cache, Gatling reports (`target/gatling`) | Mount writable project volume or dedicated output volumes. |
| sbt (`gatling-sbt-*`) | `/home/nonroot/.sbt`, `/home/nonroot/.cache/coursier/v1` | `sbt.boot.lock`, sbt global state, Coursier lock files and new artifact downloads | Contains pre-warmed caches; mounting an empty volume directly hides them. Seed an `emptyDir` from the image via an init container or redirect with `SBT_OPTS` / `COURSIER_CACHE`. |
| Maven (`gatling-maven-*`) | `<project>/target` | Compiled classes, Gatling reports (`target/gatling`) | Mount writable project volume or dedicated output volume. |
| Maven (`gatling-maven-*`) | `/home/nonroot/.m2` | Artifact downloads and metadata when dependencies are not already warmed | Contains pre-warmed `.m2` repo. Read-only works with `mvn -o` when all dependencies are cached; otherwise seed an `emptyDir` or set `-Dmaven.repo.local=<writable-path>`. |
| Gradle (`gatling-gradle-*`) | `<project>/build`, `<project>/.gradle` | Compiled classes, project-level Gradle cache, Gatling reports (`build/reports/gatling`) | Mount writable project volume or dedicated output volumes. |
| Gradle (`gatling-gradle-*`) | `/home/nonroot/.gradle` | Lock files, `caches/`, `native/`, and runtime metadata (written even with `--no-daemon`) | Contains pre-warmed Gradle cache; mounting an empty volume directly hides it. Seed an `emptyDir` from the image via an init container or set `GRADLE_USER_HOME` to a writable volume. |

### Agent sandbox images

#### `galaxioteam/galaxio-agent-runner`

Defined in `galaxio-agent-runner.Dockerfile`.

- **Base image:** `nvcr.io/nvidia/base/ubuntu:24.04` (pinned by multi-arch digest)
- **Architectures:** `linux/amd64`, `linux/arm64`
- **Installed tools:** `git` (`1:2.43.0*`) and `gh` (`2.45.0*`) via apt; `claude` (`2.1.354`), `codex` (`0.179.0`), `codex-code-mode-host`, `rg` (ripgrep), and `agy` (`1.6.1`) in `/usr/local/bin` (CLIs verified by SHA-512 during build)
- **User:** `nonroot:nonroot` (`65532:65532`), shell `/bin/bash`
- **Excluded / unset:** no JDK, no build tools, no `WORKDIR`, no `ENTRYPOINT`; `CMD` is the base image's `/bin/bash`

#### `galaxioteam/galaxio-agent-builder`

Defined in `galaxio-agent-builder.Dockerfile` (extends `galaxio-agent-runner`; not published to Docker Hub).

- **Architectures:** `linux/amd64`, `linux/arm64`
- **User:** `nonroot:nonroot` (`65532:65532`); no `WORKDIR`, no `ENTRYPOINT`; `CMD` is `/bin/bash`, inherited through the runner
- **Installed toolchains (language tools symlinked or installed in `/usr/local/bin`; base packages installed via apt):**

| Ecosystem | Pinned tools |
|---|---|
| Java, Scala, Kotlin | Eclipse Temurin JDK `25` (`/usr/local/bin/java` wrapper), sbt `1.13.2`, Maven `3.9.16`, Gradle `9.9.3` |
| Go | Go `1.27.4` (`go`, `gofmt`), golangci-lint `2.15.0` |
| TypeScript, JavaScript | Node.js `26.13.1` (`node`, `npm`, `npx`), TypeScript `7.0.2` (`tsc`), bun `1.4.5` (`bun`, `bunx`) |
| Python | uv `0.13.10` (`uv`, `uvx`), Python `3.15.2` (`python`, `python3`), ruff `0.17.6` |
| Shell | shellcheck `0.11.0`, shfmt `3.14.1` |
| Infrastructure | OpenTofu `1.13.1` (`tofu`) |
| Schema and YAML | yq `4.55.1` (mikefarah/yq), jv `0.7.0` (santhosh-tekuri/jsonschema) |
| Builds and utilities | `build-essential` (`gcc`, `make`), `curl`, `jq`, `unzip`, `zip`, `xz-utils` (`xz`) |

- **Package registry hosts (`spec.sandbox.packages` in `tenant.yaml`):**

| Ecosystem | Hosts |
|---|---|
| sbt | `repo1.maven.org` |
| Maven, Gradle | `repo.maven.apache.org`; Gradle plugins and wrapper: `plugins.gradle.org`, `plugins-artifacts.gradle.org`, `services.gradle.org` |
| TypeScript, JavaScript | `registry.npmjs.org` |
| Go | `proxy.golang.org`, `sum.golang.org` |
| Python | `pypi.org`, `files.pythonhosted.org` |
| OpenTofu | `registry.opentofu.org`; a provider released on GitHub (`hcloud`): `github.com`, `release-assets.githubusercontent.com` |

---

## How-to guides

### How to run a Gatling simulation with sbt, Maven, or Gradle

Pin an immutable `<java>-<version>` release tag (such as `21-0.3.31`) in CI and production. Because runtime images use `ENTRYPOINT ["/bin/bash", "-c"]`, pass the entire shell command as a single quoted string—do not prefix it with `-c` or `bash -c`.

Ensure the mounted project directory (or its output directory) is writable by UID/GID `65532`.

#### Run an sbt project

```bash
docker pull galaxioteam/gatling-sbt-runtime:21-0.3.31

docker run --rm \
  -v "$(pwd):/project" \
  galaxioteam/gatling-sbt-runtime:21-0.3.31 \
  'cd /project && sbt "Gatling / testOnly computerdatabase.BasicSimulation"'
```

#### Run a Maven project

```bash
docker pull galaxioteam/gatling-maven-runtime:21-0.3.31

docker run --rm \
  -v "$(pwd):/project" \
  galaxioteam/gatling-maven-runtime:21-0.3.31 \
  'cd /project && mvn -q gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation'
```

#### Run a Gradle project

```bash
docker pull galaxioteam/gatling-gradle-runtime:21-0.3.31

docker run --rm \
  -v "$(pwd):/project" \
  galaxioteam/gatling-gradle-runtime:21-0.3.31 \
  'cd /project && gradle --no-daemon gatlingRun -Dgatling.simulationClass=computerdatabase.BasicSimulation'
```

#### Package a standalone simulation image

To run without host bind mounts, derive an image from the matching runtime image and copy your project owned by `65532:65532`:

```dockerfile
FROM galaxioteam/gatling-maven-runtime:21-0.3.31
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
  galaxioteam/gatling-sbt-builder:21-0.3.31 \
  sbt "Gatling / compile"
```

### How to run Gatling in Kubernetes with a hardened `PodSpec`

The manifest below runs `galaxioteam/gatling-sbt-runtime:21-0.3.31` as non-root UID `65532`, with a read-only root filesystem, all Linux capabilities dropped, privilege escalation disabled, and the `RuntimeDefault` seccomp profile. An init container copies the image's pre-warmed sbt and Coursier caches into writable `emptyDir` volumes so they stay available under `readOnlyRootFilesystem: true`.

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
      image: galaxioteam/gatling-sbt-runtime:21-0.3.31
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
      image: galaxioteam/gatling-sbt-runtime:21-0.3.31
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
  galaxioteam/gatling-maven-debug:21-0.3.31 \
  'cd /project && curl -fsSI https://example.com && exec bash'
```

### How to build Gatling images locally

Build the chain in order, matching `JAVA_VERSION` and `BASE_VERSION` across dependent images (see [Gatling builder images](#gatling-builder-images) and [Gatling runtime and debug images](#gatling-runtime-and-debug-images) for all build arguments). These images are `linux/amd64` only: keep `--platform linux/amd64` on an arm64 host too (such as Apple Silicon), or the debug image fails to build.

1. Build `base-jdk`:

   ```bash
   docker build \
     --platform linux/amd64 \
     -f java.Dockerfile \
     --build-arg JAVA_VERSION=21 \
     -t galaxioteam/base-jdk:21-local .
   ```

2. Build a builder image (example for `sbt`; substitute `gatling-maven-builder` or `gatling-gradle-builder` for other tools):

   ```bash
   docker build \
     --platform linux/amd64 \
     -f gatling-sbt-builder.Dockerfile \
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
3. Pass both `GALAXIO_CLI_VERSION` and `GALAXIO_CLI_CHECKSUM` to `java.Dockerfile` (which supplies `/usr/local/bin/galaxio` to `base-jdk` and derived images) and `gatling-sbt-builder.Dockerfile` (which uses it during its warmup stage; a mismatch aborts the build at `sha256sum -c` before extraction):

   ```bash
   docker build \
     --platform linux/amd64 \
     --build-arg JAVA_VERSION=21 \
     --build-arg BASE_VERSION=local \
     --build-arg GALAXIO_CLI_VERSION=0.21.0 \
     --build-arg GALAXIO_CLI_CHECKSUM=f0b88607b32e516bc87f77a3d6b1cfca2798b10e99fb5e704f94e35f1392b6b5 \
     -f gatling-sbt-builder.Dockerfile \
     -t galaxioteam/gatling-sbt-builder:21-local .
   ```

### How to build and extend the agent sandbox images

#### Build `galaxio-agent-runner` and `galaxio-agent-builder` locally

Both helper scripts build for the host architecture and load into the local container engine without pushing:

```bash
scripts/build-agent-runner.sh
scripts/build-agent-builder.sh
```

#### Add project-specific tools on top of `galaxio-agent-runner`

Extend a published runner tag when a tenant needs extra packages (for example, `unzip`):

```dockerfile
FROM galaxioteam/galaxio-agent-runner:<version>
USER root
RUN apt-get update && apt-get install -y --no-install-recommends unzip && rm -rf /var/lib/apt/lists/*
USER nonroot:nonroot
```

Reference the resulting image in `tenant.yaml` under `spec.sandbox.image`. Keep all runner CLIs at their existing paths and versions, leave `WORKDIR` unset, and return to `USER nonroot:nonroot` (`65532`); the SDLC engine runs the sandbox as UID `65532` and rejects an image that lacks a required CLI or changes its version.

---

## Security, verification, and supply chain

Every published image is built with pinned, digest-verified inputs, verified as non-root UID `65532` (both OCI `config.User` and runtime `id -u`), checked against compressed size and layer budgets, and scanned with Trivy (`CRITICAL,HIGH`, fixable) before any release tag is pushed to Docker Hub. A weekly scheduled workflow (`.github/workflows/security-scan.yml`) re-scans the latest published immutable tag of each image and uploads SARIF results to GitHub Security.

Release publishing runs only in dedicated `publish-*` jobs bound to the `production` GitHub environment. Each published digest is keyless-signed with `cosign` (GitHub Actions OIDC), attested with an SPDX JSON SBOM (`anchore/sbom-action`), and attested with SLSA build provenance (`actions/attest-build-provenance`). Each image carries `org.opencontainers.image.source`, `org.opencontainers.image.revision`, and `org.opencontainers.image.created` labels.

### Verify a published image

Replace `<image>:<tag>` with a published release tag (for example `galaxioteam/gatling-maven-runtime:21-0.3.31`):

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

For `galaxioteam/galaxio-agent-runner:<version>`, the SPDX SBOM attestation is attached to each per-platform manifest (`<version>-amd64`, `<version>-arm64`), while the multi-arch index carries the `cosign` signature and SLSA provenance attestation.

### Image size budgets and BuildKit cache hit expectations

Configured in `.github/image-budgets.env` and enforced by `.github/scripts/verify-image.sh`. Exceeding the compressed size or layer budget fails CI; falling below the BuildKit cached-step threshold emits a workflow warning and prints the build duration and hit ratio in the job summary.

| Image role | Max compressed size (MB) | Max layers | Min BuildKit cache hits |
|---|---:|---:|---:|
| `base-jdk` | 160 | 12 | 50% |
| `gatling-maven-builder` | 260 | 20 | 50% |
| `gatling-maven-runtime` | 260 | 22 | 50% |
| `gatling-maven-debug` | 310 | 26 | 50% |
| `gatling-gradle-builder` | 390 | 20 | 50% |
| `gatling-gradle-runtime` | 390 | 22 | 50% |
| `gatling-gradle-debug` | 440 | 26 | 50% |
| `gatling-sbt-builder` | 750 | 22 | 50% |
| `gatling-sbt-runtime` | 750 | 24 | 50% |
| `gatling-sbt-debug` | 800 | 28 | 50% |
| `galaxio-agent-runner` | 700 | 25 | 50% |
| `galaxio-agent-builder` | 2600 | 40 | 50% |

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

`galaxioteam/galaxio-agent-runner` and `galaxioteam/galaxio-agent-builder` stand outside the Gatling chain. They target multi-architecture (`amd64` and `arm64`) Ubuntu 24.04 sandboxes for SDLC agent execution rather than Gatling load generation.

### Why Gatling images use Debian `bookworm-slim` instead of distroless

This repository does not build distroless or minimal-userspace images. The `sbt`, `mvn`, and `gradle` launcher scripts rely on `bash` and POSIX coreutils (`uname`, `dirname`, `basename`, and related utilities) that distroless images omit. Starting from `debian:bookworm-slim`, copying a stripped Eclipse Temurin JDK, and running as unprivileged user `65532:65532` keeps the attack surface narrow while preserving full compatibility with JVM build tools.

### Why runtime images are thin wrappers over builder images

`gatling-runtime.Dockerfile` is a pass-through layer over `gatling-{sbt,maven,gradle}-builder`. Rather than duplicating build-tool installation or dependency warmup, each runtime image inherits its parent builder's warmed caches (Coursier/`.sbt`, `.m2`, or `.gradle`) and adds only `ENV BUILDER_TOOL`, `ENTRYPOINT ["/bin/bash", "-c"]`, and a usage-hint `CMD`.

Splitting the chain into **builder**, **runtime**, and **debug** lets consumers separate concerns:

- **Builder** images have no custom entrypoint and fit CI pipelines or multi-stage Dockerfiles that invoke `sbt`, `mvn`, or `gradle` directly.
- **Runtime** images provide a uniform shell-command entrypoint for standalone containers and Kubernetes Jobs/Pods without shipping diagnostic binaries.
- **Debug** images layer `curl`, `git`, `jq`, `nc`, and `ps` on top of the exact runtime image so inspection environments match production dependencies without inflating runtime images.

### Why the unscoped `gatling-runtime` and `gatling-debug` repositories were replaced

Earlier releases published single unscoped repositories (`galaxioteam/gatling-runtime` and `galaxioteam/gatling-debug`, last updated at `v0.2.10` on 2026-05-24). Splitting them into `gatling-{sbt,maven,gradle}-{builder,runtime,debug}` isolates each build tool's binaries and warmed caches so sbt, Maven, and Gradle users pull only the toolchain they use.

### How `galaxio-agent-builder` handles TLS proxies in OpenShell sandboxes

In `galaxio-agent-builder`, `/usr/local/bin/java` is a wrapper script (`resources/agent-java.sh`) around `/opt/java/openjdk/bin/java`. Inside an OpenShell sandbox where an outbound proxy signs registry TLS traffic with a sandbox CA (`/run/openshell-supervisor-ca/material/ca.crt`), the wrapper builds a temporary copy of the JDK `cacerts` truststore containing that CA and configures `JDK_JAVA_OPTIONS` with the truststore path, `-Duser.home="$HOME"`, and `-Djava.net.preferIPv4Stack=true` so package downloads and local servers (including Gradle daemons) succeed. Outside OpenShell, when no sandbox CA file is present, the wrapper executes the JDK directly without modifying JVM options.
