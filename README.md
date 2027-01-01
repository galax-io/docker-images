# docker-images

Container images for Galaxio Gatling load testing (sbt, Maven, Gradle), published to Docker Hub under [`galaxioteam`](https://hub.docker.com/u/galaxioteam).

> [!WARNING]
> **Deprecated Docker Hub repositories:** `galaxioteam/gatling-runtime` and `galaxioteam/gatling-debug` are legacy unscoped images (last updated at `v0.2.10` on 2026-05-24) and are no longer maintained. Use the per-tool images `galaxioteam/gatling-{sbt,maven,gradle}-runtime` and `galaxioteam/gatling-{sbt,maven,gradle}-debug` instead. See [Published image catalog](#published-image-catalog).

## Documentation

Tutorial:

- [Run your first load test in a Galaxio image](docs/tutorials/first-load-test.md)

How-to guides:

- [Run a Gatling project in a runtime image](docs/how-to/run-a-project.md)
- [Run with a read-only root filesystem](docs/how-to/read-only-root.md)
- [Run Gatling in Kubernetes with a hardened PodSpec](docs/how-to/run-in-kubernetes.md)
- [Inspect a Gatling container with a debug image](docs/how-to/debug-a-container.md)
- [Verify a published image](docs/how-to/verify-images.md)
- [Build the images locally](docs/how-to/build-images.md)
- [Test an image](CONTRIBUTING.md#how-to-test-an-image)

Reference:

- [Images](docs/reference/images.md): build inputs and outputs, runtime contracts, writable paths, guarantees, size budgets

Explanation:

- [How the images are built up](docs/explanation/design.md)

## Published image catalog

| Image | When to use | Tags | Architecture |
|---|---|---|---|
| `galaxioteam/base-jdk` | Base image for custom JVM tooling or local Gatling builder builds. | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-sbt-builder` | CI compile/build stage for Scala sbt Gatling projects (no custom entrypoint). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-maven-builder` | CI compile/build stage for Java/Kotlin/Scala Maven Gatling projects (no custom entrypoint). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-gradle-builder` | CI compile/build stage for Java/Kotlin/Scala Gradle Gatling projects (no custom entrypoint). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-sbt-runtime` | Running Scala sbt Gatling simulations via `runtime-entrypoint.sh` (single shell command string or direct args, with `SIGTERM`/`SIGINT` forwarding). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-maven-runtime` | Running Maven Gatling simulations via `runtime-entrypoint.sh` (single shell command string or direct args, with `SIGTERM`/`SIGINT` forwarding). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-gradle-runtime` | Running Gradle Gatling simulations via `runtime-entrypoint.sh` (single shell command string or direct args, with `SIGTERM`/`SIGINT` forwarding). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-sbt-debug` | Ad-hoc inspection of sbt Gatling containers (`git`, `jq`, `nc`, `ps` added; `curl` from `base-jdk`). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-maven-debug` | Ad-hoc inspection of Maven Gatling containers (`git`, `jq`, `nc`, `ps` added; `curl` from `base-jdk`). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |
| `galaxioteam/gatling-gradle-debug` | Ad-hoc inspection of Gradle Gatling containers (`git`, `jq`, `nc`, `ps` added; `curl` from `base-jdk`). | `<java>-<version>`, `<java>-v<version>` | `linux/amd64`, `linux/arm64` |

## Tagging scheme

| Channel | Image group | Tags | Mutability | Example |
|---|---|---|---|---|
| Release | `base-jdk`, `gatling-{sbt,maven,gradle}-{builder,runtime,debug}` | `<java>-<version>`, `<java>-v<version>` | Immutable | `21-0.12.0`, `17-0.12.0` |

- Only immutable release tags (`<java>-<version>`, `<java>-v<version>`) are published to Docker Hub; each release publishes only the images that changed in that release.
- Supported `<java>` values for the Gatling image chain: `17`, `21`.
- No `latest` tag is published for any image in this repository.
- Image sizes and current release tags are listed on [Docker Hub (`galaxioteam`)](https://hub.docker.com/u/galaxioteam).
