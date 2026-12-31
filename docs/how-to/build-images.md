# Build the images locally

Build the chain in order, matching `JAVA_VERSION` and `BASE_VERSION` across dependent images (see [Gatling builder images](../reference/images.md#gatling-builder-images) and [Gatling runtime and debug images](../reference/images.md#gatling-runtime-and-debug-images) for all build arguments). All images (`base-jdk` and the `gatling-{sbt,maven,gradle}-*` chains) are built and published for `linux/amd64` and `linux/arm64`. The commands below build for `linux/amd64`; pass `--platform linux/arm64` to build for arm64.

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

## Override `GALAXIO_CLI_VERSION` with checksum verification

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

## Related

- [Test an image](../../CONTRIBUTING.md#how-to-test-an-image)
