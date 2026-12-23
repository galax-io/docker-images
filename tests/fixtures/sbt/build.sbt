enablePlugins(GatlingPlugin)

scalaVersion := "2.13.18"

libraryDependencies += "io.gatling.highcharts" % "gatling-charts-highcharts" % "3.13.5" % "test"
libraryDependencies += "io.gatling" % "gatling-test-framework" % "3.13.5" % "test"
