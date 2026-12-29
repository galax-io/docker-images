#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

gatling_version="${1:?gatling version is required}"
gradle_user_home="${GRADLE_USER_HOME:-/home/gradle/.gradle}"
workdir="$(mktemp -d)"
trap 'rm -rf "${workdir}"' EXIT

mkdir -p "${workdir}/src/gatling/java/computerdatabase" "${workdir}/src/gatling/resources"

cat >"${workdir}/settings.gradle" <<'EOF'
rootProject.name = 'gatling-gradle-builder-warmup'
EOF

cat >"${workdir}/build.gradle" <<EOF
plugins {
  id 'java'
  id 'io.gatling.gradle' version '3.13.5.4'
}

repositories {
  mavenCentral()
}

dependencies {
  gatling "io.gatling.highcharts:gatling-charts-highcharts:${gatling_version}"
}
EOF

cat >"${workdir}/src/gatling/java/computerdatabase/BasicSimulation.java" <<'JAVA'
package computerdatabase;

import static io.gatling.javaapi.core.CoreDsl.atOnceUsers;
import static io.gatling.javaapi.core.CoreDsl.scenario;
import static io.gatling.javaapi.http.HttpDsl.http;
import static io.gatling.javaapi.http.HttpDsl.status;

import io.gatling.javaapi.core.ScenarioBuilder;
import io.gatling.javaapi.core.Simulation;
import io.gatling.javaapi.http.HttpProtocolBuilder;

public class BasicSimulation extends Simulation {
  HttpProtocolBuilder httpProtocol =
      http.baseUrl("https://computer-database.gatling.io")
          .acceptHeader("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8");

  ScenarioBuilder scn =
      scenario("basic")
          .exec(http("home").get("/").check(status().is(200)));

  {
    setUp(scn.injectOpen(atOnceUsers(1))).protocols(httpProtocol);
  }
}
JAVA

(
  cd "${workdir}"
  gradle --no-daemon gatlingClasses
)
rm -rf "${gradle_user_home}/daemon" "${gradle_user_home}/native"
