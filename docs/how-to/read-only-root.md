# Run with a read-only root filesystem

Give the container a writable mount at `/tmp` and at the paths your build tool writes: see [Writable paths](../reference/images.md#writable-paths-for-read-only-root-filesystems).

## sbt images: point `HOME` at a writable path

The `sbt` wrapper of these images copies the warmed caches into a writable `HOME` when they cannot be written where they are ([why](../explanation/design.md#why-sbt-in-the-images-is-a-wrapper)).

```bash
docker run --rm --read-only --tmpfs /tmp:rw,exec --env HOME=/tmp galaxioteam/gatling-sbt-builder:<java>-<version> sbt --version
```

Where the image's `SBT_OPTS` is kept, as with `docker run` and Kubernetes, the wrapper strips the `/home/nonroot` cache-path flags from `SBT_OPTS` while keeping the other flags it holds (such as `-Dconfig.override_with_env_vars=true`, custom heap flags, and user-supplied cache paths):

```bash
docker run --rm --read-only --tmpfs /tmp:rw,exec --env HOME=/tmp -v "$(pwd):/project" galaxioteam/gatling-sbt-runtime:<java>-<version> 'cd /project && sbt "Gatling / compile"'
```

Images from `0.13.0` onward do not need `--env SBT_OPTS=`. On `0.12.0` and earlier, pass `--env SBT_OPTS=` to clear the image's `/home/nonroot` cache-path flags. On Linux, ensure the mounted `/project` directory is writable by UID `65532` (or pass `-u`).

## Related

- [Run in Kubernetes with a hardened PodSpec](run-in-kubernetes.md)
