# Images reference

The catalog of published images and their tags is in the [README](../../README.md#published-image-catalog).

## Base JDK image (`galaxioteam/base-jdk`)

Defined in `java.Dockerfile`.

- **Base OS:** `debian:bookworm-slim`
- **JDK:** Eclipse Temurin JDK (`17` or `21`), stripped of `lib/src.zip`, `demo`, `man`, and `jmods`, installed at `/opt/java/openjdk`
- **Installed packages:** `bash`, `ca-certificates`, `curl`
- **Bundled CLI:** `galaxio` (`0.27.1`) at `/usr/local/bin/galaxio`, verified by SHA-256 checksum during build
- **User and workdir:** `nonroot:nonroot` (`65532:65532`), shell `/usr/sbin/nologin`, `WORKDIR /home/nonroot`
- **Default environment:**
  - `JAVA_HOME=/opt/java/openjdk`
  - `JAVA_OPTS_COMMON="-Dconfig.override_with_env_vars=true -Dfile.encoding=UTF-8"`
  - `LANG=C.UTF-8`, `LC_ALL=C.UTF-8`, `TZ=UTC`
  - `PATH=/opt/java/openjdk/bin:/usr/local/bin:/usr/bin:/bin`
- **Entrypoint / CMD:** inherits `debian:bookworm-slim` defaults (no custom `ENTRYPOINT`)

## Gatling builder images

All three builder images are built from `gatling-builder.Dockerfile` (requiring `BUILDER_TOOL=sbt|maven|gradle`, with no default), extend `${BASE_IMAGE}:${JAVA_VERSION}-${BASE_VERSION}` (default `BASE_IMAGE=galaxioteam/base-jdk`), run as `nonroot:nonroot` (`65532:65532`), set `WORKDIR /home/nonroot`, and define no custom `ENTRYPOINT`.

### Inputs and outputs

| Image (`Dockerfile`) | Build-time inputs (`ARG` defaults) | Runtime inputs | Baked-in tools and warmed caches | Runtime outputs |
|---|---|---|---|---|
| `galaxioteam/gatling-sbt-builder` (`gatling-builder.Dockerfile`, `BUILDER_TOOL=sbt`) | `JAVA_VERSION=21`, `BASE_VERSION` (required), `SBT_VERSION=1.13.2`, `SCALA_VERSION=2.13.18`, `SCALA_CHECKSUM=1834d09fd5c78ec77e9a933ab76c724280a8ec9595a332a6112823787a9ac3e6`, `GATLING_VERSION=3.13.5`, `GATLING_SBT_VERSION=4.18.1`, `PICATINNY_VERSION=1.32.1`, `GALAXIO_CLI_VERSION=0.27.1`, `GALAXIO_CLI_CHECKSUM` | Mounted sbt project (`build.sbt`, `project/`, `src/`); optional `SBT_OPTS`, `GATLING_JAVA_OPTS`, `JAVA_OPTS_COMMON` | `sbt` `1.13.2` (`/usr/share/sbt`, `/usr/local/bin/sbt`), Scala `2.13.18` (`/usr/share/scala`, SHA-256 verified), `galaxio` `0.27.1`, `git`; `/usr/local/bin/sbt` is a wrapper over the launcher script; caches warmed in `/opt/sbt-cache` (linked from `/home/nonroot/.sbt` and `/home/nonroot/.cache`) (Gatling `3.13.5`, `gatling-test-framework` `3.13.5`, `gatling-sbt` `4.18.1`, `gatling-picatinny` `1.32.1`, Kafka/JDBC/AMQP plugins from `galax-io/templates-gatling` `v0.17.3`) | Compiled classes under `<project>/target/` and `<project>/project/target/`; Gatling reports under `<project>/target/gatling/` |
| `galaxioteam/gatling-maven-builder` (`gatling-builder.Dockerfile`, `BUILDER_TOOL=maven`) | `JAVA_VERSION=21`, `BASE_VERSION` (required), `MAVEN_VERSION=3.9.16`, `GATLING_VERSION=3.13.5` | Mounted Maven project (`pom.xml`, `src/test/`); optional `MAVEN_OPTS`, `JAVA_OPTS_COMMON` | Apache Maven `3.9.16` (`/usr/share/maven`), `galaxio` `0.27.1`; warmed `/home/nonroot/.m2` (`gatling-charts-highcharts` `3.13.5`, `gatling-maven-plugin` `4.16.3`) | Compiled classes under `<project>/target/`; Gatling reports under `<project>/target/gatling/` |
| `galaxioteam/gatling-gradle-builder` (`gatling-builder.Dockerfile`, `BUILDER_TOOL=gradle`) | `JAVA_VERSION=21`, `BASE_VERSION` (required), `GRADLE_VERSION=8.14.9`, `GATLING_VERSION=3.13.5` | Mounted Gradle project (`build.gradle`, `settings.gradle`, `src/gatling/`); optional `GRADLE_OPTS`, `JAVA_OPTS_COMMON` | Gradle `8.14.9` (`/opt/gradle`), `galaxio` `0.27.1`; warmed `/home/nonroot/.gradle` (`io.gatling.gradle` `3.13.5.4`, `gatling-charts-highcharts` `3.13.5`) | Compiled classes under `<project>/build/`; project state under `<project>/.gradle/`; Gatling reports under `<project>/build/reports/gatling/` |

### Builder environment variables

| Image | Environment variables |
|---|---|
| `gatling-sbt-builder` | `HOME=/home/nonroot`, `SBT_HOME=/home/nonroot/.sbt`, `COURSIER_CACHE=/home/nonroot/.cache/coursier/v1`, `SCALA_HOME=/usr/share/scala`, `JAVA_OPTS_COMMON`, `SBT_OPTS` (`-Dconfig.override_with_env_vars=true -Dfile.encoding=UTF-8 -Dsbt.rootdir=true -Dsbt.ci=true -Dsbt.boot.directory=/home/nonroot/.sbt/boot -Dsbt.global.base=/home/nonroot/.sbt -Dcoursier.cache=/home/nonroot/.cache/coursier/v1`), `GATLING_JAVA_OPTS` (`-Dconfig.override_with_env_vars=true -Dfile.encoding=UTF-8 -XX:+HeapDumpOnOutOfMemoryError -XX:InitialRAMPercentage=50.0 -XX:MaxRAMPercentage=80.0 -XX:+UseG1GC`) |
| `gatling-maven-builder` | `HOME=/home/nonroot`, `MAVEN_HOME=/usr/share/maven`, `MAVEN_CONFIG=/home/nonroot/.m2`, `MAVEN_OPTS="-Djava.awt.headless=true -Dfile.encoding=UTF-8"` |
| `gatling-gradle-builder` | `HOME=/home/nonroot`, `GRADLE_HOME=/opt/gradle`, `GRADLE_USER_HOME=/home/nonroot/.gradle`, `GRADLE_OPTS="-Djava.awt.headless=true -Dfile.encoding=UTF-8"` |

### `galaxio-cli` build arguments (`java.Dockerfile`, `gatling-builder.Dockerfile`)

| Argument | Default | Description |
|---|---|---|
| `GALAXIO_CLI_VERSION` | `0.27.1` | Release version of `galaxio-cli` to download. |
| `GALAXIO_CLI_CHECKSUM` | `ac660eb5a97cb088547c024e34b89215db81463b02116a6bdfe0a8c4b4c1f1e2` | SHA-256 digest of `galaxio_<VERSION>_linux_amd64.tar.gz` verified by `sha256sum -c` before extraction. |
| `GALAXIO_CLI_CHECKSUM_ARM64` | `5503b16707a0ca486d35e1f8008d51234a4ec7cf72fd8912478564f015432b0e` | The same for `galaxio_<VERSION>_linux_arm64.tar.gz`. |

## Gatling runtime and debug images

### Runtime images (`gatling-{sbt,maven,gradle}-runtime`)

Built from `gatling-runtime.Dockerfile` as a pass-through wrapper on top of the matching `gatling-{sbt,maven,gradle}-builder` image.

- **Build arguments:** `BUILDER_IMAGE` (default `galaxioteam/gatling-sbt-builder`), `BUILDER_TOOL` (default `sbt`), `BUILDER_VERSION` (required)
- **Added environment:** `BUILDER_TOOL=${BUILDER_TOOL}`
- **Inherited state:** JDK, build tool, `galaxio` CLI, warmed caches, `WORKDIR /home/nonroot`, `USER nonroot:nonroot` (`65532:65532`)
- **Entrypoint:** `["/usr/local/bin/runtime-entrypoint.sh"]` — pass a single shell command string or direct command arguments (`SIGTERM`/`SIGINT` forwarded to the process group; interactive TTY runs `exec`)
- **Default `CMD`:** prints a usage hint only; no simulation project is bundled in the image

### Debug images (`gatling-{sbt,maven,gradle}-debug`)

Built from `gatling-debug.Dockerfile` on top of the matching `gatling-{sbt,maven,gradle}-runtime` image.

- **Build arguments:** `RUNTIME_IMAGE` (default `galaxioteam/gatling-sbt-runtime`), `RUNTIME_VERSION` (required)
- **Added utilities:** `git`, `jq`, `nc` (`netcat` symlink), `ps` (`procps`) copied with their shared libraries (`curl` is already in `base-jdk`; `git` is already in the sbt images)
- **Inherited state:** identical `ENTRYPOINT ["/usr/local/bin/runtime-entrypoint.sh"]`, `CMD`, `USER nonroot:nonroot` (`65532:65532`), and warmed caches from the parent runtime image

## Writable paths for read-only root filesystems

When running any Gatling image with `--read-only` (Docker) or `readOnlyRootFilesystem: true` (Kubernetes), the container user (`65532:65532`) requires writable mounts at the paths below.

| Scope | Path | Written by | Pre-warmed cache note |
|---|---|---|---|
| All Gatling images | `/tmp` | JVM (`hsperfdata_*`, `java.io.tmpdir`), native libraries, build temp files | Empty at startup. In Docker, `--tmpfs /tmp` defaults to `noexec`, which breaks extracted native libraries (Netty `netty_tcnative`, Jansi, Gradle native); use `--tmpfs /tmp:rw,exec`. Kubernetes `emptyDir` allows `exec` by default. |
| sbt (`gatling-sbt-*`) | `<project>/target`, `<project>/project/target` | Compiled classes, Zinc incremental cache, Gatling reports (`target/gatling`) | Mount writable project volume or dedicated output volumes. |
| sbt (`gatling-sbt-*`) | `/home/nonroot/.sbt`, `/home/nonroot/.cache/coursier/v1` | `sbt.boot.lock`, sbt global state, Coursier lock files and new artifact downloads | Links into `/opt/sbt-cache`, which holds the pre-warmed caches; mounting an empty volume directly hides them. Seed an `emptyDir` from the image via an init container, or leave the caches read-only and give `sbt` a writable `HOME`: in copy mode the wrapper strips `/home/nonroot` cache-path flags from `SBT_OPTS` while keeping other flags ([how](../how-to/read-only-root.md)). |
| Maven (`gatling-maven-*`) | `<project>/target` | Compiled classes, Gatling reports (`target/gatling`) | Mount writable project volume or dedicated output volume. |
| Maven (`gatling-maven-*`) | `/home/nonroot/.m2` | Artifact downloads and metadata when dependencies are not already warmed | Contains pre-warmed `.m2` repo. Read-only works with `mvn -o` when all dependencies are cached; otherwise seed an `emptyDir` or set `-Dmaven.repo.local=<writable-path>`. |
| Gradle (`gatling-gradle-*`) | `<project>/build`, `<project>/.gradle` | Compiled classes, project-level Gradle cache, Gatling reports (`build/reports/gatling`) | Mount writable project volume or dedicated output volumes. |
| Gradle (`gatling-gradle-*`) | `/home/nonroot/.gradle` | Lock files, `caches/`, `native/`, and runtime metadata (written even with `--no-daemon`) | Contains pre-warmed Gradle cache; mounting an empty volume directly hides it. Seed an `emptyDir` from the image via an init container or set `GRADLE_USER_HOME` to a writable volume. |

## Published image guarantees

Every published image is built with pinned, digest-verified inputs, verified as non-root UID `65532` (both OCI `config.User` and runtime `id -u`), checked against compressed size and layer budgets, and scanned with Trivy (`CRITICAL,HIGH`, excluding unfixed vulnerabilities and active expiring exceptions) before any release tag is pushed to Docker Hub. The latest published immutable tag (`<java>-<X.Y.Z>`) of each image is re-scanned weekly with Trivy, with results uploaded to GitHub Security.

Each published digest is keyless-signed with `cosign` (GitHub Actions OIDC), attested with an SPDX JSON SBOM, and attested with SLSA build provenance (starting with `v0.8.0`). For a multi-arch image the SBOM on the tag describes `linux/amd64`; the SBOM of `linux/arm64` is attested on that platform's manifest digest. Each image carries `org.opencontainers.image.source`, `org.opencontainers.image.revision`, and `org.opencontainers.image.created` labels.

To check them, see [Verify a published image](../how-to/verify-images.md).

## Image size and layer budgets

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
