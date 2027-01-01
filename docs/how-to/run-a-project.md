# Run a Gatling project in a runtime image

Pin an immutable `<java>-<version>` release tag (such as `21-0.12.0`) in CI and production. The runtime entrypoint (`/usr/local/bin/runtime-entrypoint.sh`) accepts either a single quoted shell command (without `-c` or `bash -c`) or direct command arguments (for example `docker run --rm <image> java -version` or `docker run -it <image> bash`), keeps stdin open, and forwards `SIGTERM`/`SIGINT` to the command's process group so JVM shutdown hooks finish before exit. With an interactive TTY it replaces itself via `exec`.

Ensure the mounted project directory (or its output directory) is writable by UID/GID `65532`.

## Run an sbt project

```bash
docker pull galaxioteam/gatling-sbt-runtime:21-0.12.0

docker run --rm \
  -v "$(pwd):/project" \
  galaxioteam/gatling-sbt-runtime:21-0.12.0 \
  'cd /project && sbt "Gatling / testOnly computerdatabase.BasicSimulation"'
```

The image does not carry `kafka-streams`. A Kafka project created from `templates-gatling` before `0.16.10` declares it without using it: to run such a project without network access, delete the `"org.apache.kafka" % "kafka-streams"` line from its `project/Dependencies.scala`. With network access sbt downloads it.

## Run a Maven project

```bash
docker pull galaxioteam/gatling-maven-runtime:21-0.12.0

docker run --rm \
  -v "$(pwd):/project" \
  galaxioteam/gatling-maven-runtime:21-0.12.0 \
  'cd /project && mvn -q gatling:test -Dgatling.simulationClass=computerdatabase.BasicSimulation'
```

## Run a Gradle project

```bash
docker pull galaxioteam/gatling-gradle-runtime:21-0.12.0

docker run --rm \
  -v "$(pwd):/project" \
  galaxioteam/gatling-gradle-runtime:21-0.12.0 \
  'cd /project && gradle --no-daemon gatlingRun -Dgatling.simulationClass=computerdatabase.BasicSimulation'
```

## Package a standalone simulation image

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

## Run commands directly in a builder image

Builder images (`galaxioteam/gatling-{sbt,maven,gradle}-builder`) define no custom `ENTRYPOINT`, so pass the build tool command directly as arguments:

```bash
docker run --rm \
  -v "$(pwd):/project" \
  -w /project \
  galaxioteam/gatling-sbt-builder:21-0.12.0 \
  sbt "Gatling / compile"
```

## Related

- [Run your first load test](../tutorials/first-load-test.md), if you have no project yet
- [Run with a read-only root filesystem](read-only-root.md)
- [Images reference](../reference/images.md)
