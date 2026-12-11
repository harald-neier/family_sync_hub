package at.familysynchub.family_sync_hub

import java.net.*
import java.util.concurrent.*
import org.json.JSONObject

class HubHttpServer(private val address: InetAddress) {
    private val socket = ServerSocket()
    private val workers = ThreadPoolExecutor(4, 4, 0, TimeUnit.SECONDS, ArrayBlockingQueue(8))
    private val clients = ConcurrentHashMap.newKeySet<Socket>()
    fun start() {
        try { socket.reuseAddress = true; socket.bind(InetSocketAddress(address, 8765)) } catch (e: Exception) { close(); throw e }
        Thread {
            while (!socket.isClosed) {
                try {
                    val client = socket.accept(); clients.add(client)
                    try { workers.execute { try { handle(client) } catch (_: Exception) {} finally { clients.remove(client); client.close() } } }
                    catch (_: RejectedExecutionException) { clients.remove(client); client.close() }
                } catch (_: Exception) { if (socket.isClosed) break }
            }
        }.apply { name = "hub-http"; start() }
    }
    private fun handle(client: Socket) {
        client.soTimeout = 2000
        val input = client.getInputStream()
        val header = java.io.ByteArrayOutputStream()
        val deadline = android.os.SystemClock.elapsedRealtime() + 3000
        var tail = 0
        while (header.size() < 8192 && android.os.SystemClock.elapsedRealtime() < deadline) {
            val b = input.read(); if (b < 0) return
            header.write(b); tail = (tail shl 8) or b
            if (tail == 0x0d0a0d0a) break
        }
        if (tail != 0x0d0a0d0a) return
        val parts = header.toString("US-ASCII").substringBefore("\r\n").split(' ')
        if (parts.size != 3) return
        HubState.requests.incrementAndGet()
        val path = parts[1]
        val code = if (parts[0] != "GET") "405 Method Not Allowed" else if (path == "/api/v1/health" || path == "/api/v1/status") "200 OK" else "404 Not Found"
        val json = JSONObject()
        if (code.startsWith("200")) {
            json.put("status", "ok").put("name", "Family Sync Hub").put("version", "0.1.0")
            if (path.endsWith("status")) json.put("uptime", HubState.snapshot()["uptime"]).put("requests", HubState.requests.get())
        } else json.put("error", code)
        val body = json.toString().toByteArray(Charsets.UTF_8)
        val output = client.getOutputStream()
        output.write("HTTP/1.1 $code\r\nContent-Type: application/json\r\nContent-Length: ${body.size}\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n".toByteArray(Charsets.US_ASCII)); output.write(body); output.flush()
    }
    fun close() { try { socket.close() } catch (_: Exception) {}; workers.shutdownNow(); clients.forEach { try { it.close() } catch (_: Exception) {} }; clients.clear() }
}
