# Run with a read-only root filesystem

Give the container a writable mount at `/tmp` and at the paths your build tool writes: see [Writable paths](../reference/images.md#writable-paths-for-read-only-root-filesystems).

## sbt images: point `HOME` at a writable path

The `sbt` wrapper of these images copies the warmed caches into a writable `HOME` when they cannot be written where they are ([why](../explanation/design.md#why-sbt-in-the-images-is-a-wrapper)).

```bash
docker run --rm --read-only --tmpfs /tmp:rw,exec --env HOME=/tmp galaxioteam/gatling-sbt-builder:<java>-<version> sbt --version
```

Where the environment variables are kept, as with `docker run` and Kubernetes, the image's `SBT_OPTS` overrides the paths the wrapper sets, and compiling or running a simulation then fails with `failed to create lock file /home/nonroot/.sbt/boot/sbt.boot.lock`. Clear the variable, which also drops the other flags it holds:

```bash
docker run --rm --read-only --tmpfs /tmp:rw,exec --env HOME=/tmp --env SBT_OPTS= -v "$(pwd):/project" galaxioteam/gatling-sbt-runtime:21-0.12.0 'cd /project && sbt "Gatling / compile"'
```

## Related

- [Run in Kubernetes with a hardened PodSpec](run-in-kubernetes.md)
