package computerdatabase

import com.sun.net.httpserver.HttpServer
import io.gatling.core.Predef._
import io.gatling.http.Predef._

import java.net.{InetAddress, InetSocketAddress}
import scala.concurrent.duration._

class BasicSimulation extends Simulation {

  private val server = HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress, 0), 0)
  server.createContext(
    "/",
    exchange => {
      exchange.sendResponseHeaders(200, -1)
      exchange.close()
    }
  )
  server.start()

  val httpProtocol = http
    .baseUrl(s"http://127.0.0.1:${server.getAddress.getPort}")

  val scn = scenario("BasicSimulation")
    .exec(
      http("home")
        .get("/")
        .check(status.is(200))
    )

  setUp(
    scn.inject(atOnceUsers(1))
  ).protocols(httpProtocol)
    .maxDuration(30.seconds)
    .assertions(global.successfulRequests.count.is(1))

  after(server.stop(0))
}
