#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Puts an empty rt.jar where the sbt launcher script keeps its export of the JDK classes, a 60 MB file per JDK version.
# The launcher exports the classes again when the file is missing; only Scala releases without Java 9 support read it.
# Usage: sbt-rt-stub.sh <sbt-launch.jar>

set -euo pipefail

launcher="${1:?usage: sbt-rt-stub.sh <sbt-launch.jar>}"

rt_dir="$(java -jar "${launcher}" --rt-ext-dir | tr -d '\r' | grep java9-rt-ext-)"
empty_dir="$(mktemp -d)"
trap 'rmdir "${empty_dir}"' EXIT

mkdir -p "${rt_dir}"
jar --create --file "${rt_dir}/rt.jar" -C "${empty_dir}" .
