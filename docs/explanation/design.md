# How the images are built up

## Image inheritance hierarchy

Every Gatling image in this repository follows one linear chain starting from `debian:bookworm-slim`:

```text
debian:bookworm-slim
└── galaxioteam/base-jdk                  (java.Dockerfile, Java 17 & 21)
    ├── galaxioteam/gatling-sbt-builder    → galaxioteam/gatling-sbt-runtime    → galaxioteam/gatling-sbt-debug
    ├── galaxioteam/gatling-maven-builder  → galaxioteam/gatling-maven-runtime  → galaxioteam/gatling-maven-debug
    └── galaxioteam/gatling-gradle-builder → galaxioteam/gatling-gradle-runtime → galaxioteam/gatling-gradle-debug
```

`galaxioteam/galaxio` (the image of [galax-io/galaxio-cli](https://github.com/galax-io/galaxio-cli)) is not a parent of any image in this repository; `java.Dockerfile` installs only the verified `galaxio` binary directly onto `debian:bookworm-slim`.

## Why Gatling images use Debian `bookworm-slim` instead of distroless

This repository does not build distroless or minimal-userspace images. The `sbt`, `mvn`, and `gradle` launcher scripts rely on `bash` and POSIX coreutils (`uname`, `dirname`, `basename`, and related utilities) that distroless images omit. Starting from `debian:bookworm-slim`, copying a stripped Eclipse Temurin JDK, and running as unprivileged user `65532:65532` keeps the attack surface narrow while preserving full compatibility with JVM build tools.

## Why runtime images are thin wrappers over builder images

`gatling-runtime.Dockerfile` is a pass-through layer over `gatling-{sbt,maven,gradle}-builder`. Rather than duplicating build-tool installation or dependency warmup, each runtime image inherits its parent builder's warmed caches (Coursier/`.sbt`, `.m2`, or `.gradle`) and adds only `ENV BUILDER_TOOL`, `ENTRYPOINT ["/usr/local/bin/runtime-entrypoint.sh"]` (for signal forwarding while preserving the single-string shell contract and direct multi-arg execution), and a usage-hint `CMD`.

Splitting the chain into **builder**, **runtime**, and **debug** lets consumers separate concerns:

- **Builder** images have no custom entrypoint and fit CI pipelines or multi-stage Dockerfiles that invoke `sbt`, `mvn`, or `gradle` directly.
- **Runtime** images provide a uniform shell-command entrypoint for standalone containers and Kubernetes Jobs/Pods without shipping diagnostic binaries.
- **Debug** images layer `git`, `jq`, `nc`, and `ps` on top of the exact runtime image (`curl` is already in `base-jdk`) so inspection environments match production dependencies without inflating runtime images.

## Why `sbt` in the images is a wrapper

`/home/nonroot`, the working directory of the sbt images, has mode `1777`: a sandbox that runs the image under its own UID needs to write there, and the sticky bit keeps that user from removing the files of `65532`.

The warmed sbt caches are in `/opt/sbt-cache`; `/home/nonroot/.sbt` and `/home/nonroot/.cache` link to them. `sbt` in these images is a wrapper over the sbt launcher script. It changes nothing while the cache can be written. When it cannot and `HOME` can (a read-only root filesystem, or a sandbox that allows `/opt` but not `/home`), the wrapper copies the caches into `HOME` once, about 400 MB, points sbt at the copy, and strips `/home/nonroot` cache-path entries from `SBT_OPTS` while preserving other flags (including user-supplied cache paths). It does not need the image's environment variables, so it also works where a sandbox drops them.

## Why the unscoped `gatling-runtime` and `gatling-debug` repositories were replaced

Earlier releases published single unscoped repositories (`galaxioteam/gatling-runtime` and `galaxioteam/gatling-debug`, last updated at `v0.2.10` on 2026-05-24). Splitting them into `gatling-{sbt,maven,gradle}-{builder,runtime,debug}` isolates each build tool's binaries and warmed caches so sbt, Maven, and Gradle users pull only the toolchain they use.
