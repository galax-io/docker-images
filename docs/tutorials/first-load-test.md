# Run your first load test in a Galaxio image

In this tutorial you create a Gatling project and run it inside a Galaxio image. You do not install Java, sbt or Gatling: everything is in the image. At the end you have a report of your load test on your machine, like this summary:

```text
> request count                                                                      |        62 |        62 |         0
> mean throughput (rps)                                                              |      4.43 |      4.43 |         -
```

## Prerequisites

- Docker
- Access to the internet: the first run downloads a few build tool files

## 1. Start a server to test

Make a network for the two containers and start a small HTTP server in it:

```bash
docker network create galaxio-tutorial
docker run -d --name httpbin --network galaxio-tutorial mccutchen/go-httpbin:2.22.1
```

Docker prints the ID of the new network and then the ID of the container. The server is now at `http://httpbin:8080` for every container of this network.

## 2. Open a shell in the Gatling image

```bash
docker run -it --name gatling --network galaxio-tutorial galaxioteam/gatling-sbt-runtime:21-0.12.0 bash
```

Your prompt changes: you are inside the container, in `/home/nonroot`. Run the commands of steps 3 to 6 here.

## 3. Create a project

The image has the `galaxio` command line. Use it to create a Scala project from a template:

```bash
galaxio template init gatling/scala-sbt --destination ~/load-test
cd ~/load-test
```

The first command ends with a line like `Rendered gatling/scala-sbt to /home/nonroot/load-test (18 files)`.

## 4. Run one virtual user

A project has a smoke simulation, `Debug`: one virtual user that sends one request. Run it first to see that the project and the server work:

```bash
sbt -batch -DbaseUrl=http://httpbin:8080 "Gatling/testOnly org.galaxio.performance.myservice.Debug"
```

`baseUrl` is the address of the server under test. The first run takes a few minutes: sbt downloads what the project needs and compiles it. The run ends with:

```text
> request count                                                                      |         1 |         1 |         0
...
[info] Simulation Debug successful.
```

The columns are the total, the successful and the failed requests.

## 5. Put load on the server

`Stability` is a load simulation: it raises the number of requests to a target and holds it there. Run it with 300 requests a minute, raised for 5 seconds and held for 10:

```bash
sbt -batch -DbaseUrl=http://httpbin:8080 -Dintensity="300 rpm" \
    -DrampDuration="5 seconds" -DstageDuration="10 seconds" -DtestDuration="30 seconds" \
    "Gatling/testOnly org.galaxio.performance.myservice.Stability"
```

This time `request count` is about 60, all of them successful, and the run ends with `Simulation Stability successful.`

## 6. Read the result

```bash
galaxio report gatling
```

It reads the newest run and prints how many requests succeeded and failed, the response time percentiles in milliseconds, and the share of answers under 800 ms.

Leave the container:

```bash
exit
```

## 7. Open the report in your browser

Gatling also wrote an HTML report for each run. Copy the reports from the stopped container to your machine:

```bash
docker cp gatling:/home/nonroot/load-test/target/gatling ./gatling-report
```

Open `gatling-report/stability-<timestamp>/index.html` in a browser. The charts show the number of requests a second rising for 5 seconds and then holding.

## Clean up

```bash
docker rm -f gatling httpbin
docker network rm galaxio-tutorial
```

## Next steps

- [Run your own project in a runtime image](../how-to/run-a-project.md)
- [Images reference](../reference/images.md): what each image carries
- [How the images are built up](../explanation/design.md)
