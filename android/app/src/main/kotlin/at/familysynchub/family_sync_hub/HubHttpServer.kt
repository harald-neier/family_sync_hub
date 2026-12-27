package at.familysynchub.family_sync_hub

import java.net.*
import java.util.concurrent.*
import java.util.concurrent.atomic.AtomicLong
import org.json.JSONObject

class HubHttpServer(
    private val address: InetAddress,
    private val security: HubSecurity,
    private val data: HubData,
    private val port: Int = 8765,
    private val demo: Boolean = false
) {
    init {
        require(security.demo == demo && data.inMemory == demo)
        require(if (demo) address.isLoopbackAddress && port == 0 else port == 8765)
    }
    private val demoRequests = AtomicLong()
    private val started = android.os.SystemClock.elapsedRealtime()
    val boundPort: Int get() = socket.localPort
    private val socket = security.socket()
    private val workers = ThreadPoolExecutor(4, 4, 0, TimeUnit.SECONDS, ArrayBlockingQueue(8))
    private val clients = ConcurrentHashMap.newKeySet<Socket>()
    fun start() {
        try { socket.reuseAddress = true; socket.bind(InetSocketAddress(address, port)) } catch (e: Exception) { close(); throw e }
        Thread {
            while (!socket.isClosed) {
                try {
                    val client = socket.accept(); clients.add(client)
                    if (socket.isClosed) { clients.remove(client); client.close(); break }
                    try { workers.execute { try { handle(client) } catch (e: Exception) { if (!demo) HubState.log("HTTPS: ${e.javaClass.simpleName}: ${e.message}"); android.util.Log.e("FamilySyncHub", if (demo) "Demo HTTPS error" else "HTTPS error", e) } finally { clients.remove(client); client.close() } } }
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
        if (demo) demoRequests.incrementAndGet() else HubState.requests.incrementAndGet()
        val path = parts[1]
        var code = if (parts[0] != "GET") "405 Method Not Allowed" else if (path == "/api/v1/health" || path == "/api/v1/status") "200 OK" else "404 Not Found"
        var json = JSONObject()
        val headers = header.toString("US-ASCII").split("\r\n").drop(1).mapNotNull { line ->
            val i = line.indexOf(':'); if (i < 0) null else line.substring(0,i).lowercase() to line.substring(i+1).trim()
        }.toMap()
        if (parts[0] == "POST" && path == "/api/v1/pair") {
            val n = headers["content-length"]?.toIntOrNull() ?: 0
            if (n in 1..2048 && !headers.containsKey("transfer-encoding")) {
                val bytes = ByteArray(n); java.io.DataInputStream(input).readFully(bytes)
                val request = JSONObject(String(bytes, Charsets.UTF_8))
                val paired = security.pair(request.optString("code"), request.optString("name"), request.optString("appId"), data)
                if (paired != null) { json = paired; code = "201 Created" } else code = "403 Forbidden"
            } else code = "400 Bad Request"
        } else if (parts[0] == "GET" && path == "/api/v1/device") {
            val device = security.device(headers["authorization"]?.removePrefix("Bearer ") ?: "")
            if (device != null) { json = device; code = "200 OK" } else code = "403 Forbidden"
        } else if (path.startsWith("/api/v1/sync/")) {
            val segments = path.removePrefix("/api/v1/sync/").split('/')
            val token = headers["authorization"]?.removePrefix("Bearer ") ?: ""
            val device = security.device(token)?.optString("id")
            if (segments.size != 3 || segments.any { !it.matches(Regex("[A-Za-z0-9_-]{1,100}")) }) code = "400 Bad Request"
            else if (device == null || !security.authorized(token, segments[0])) code = "403 Forbidden"
            else {
                val (app, scope, action) = segments
                val mode = data.mode(device,app,scope)
                val vocCatalog = app == "voc_wizard" && scope == "vw_catalog_v2"
                val vocProgress = app == "voc_wizard" && scope == "vw_progress_v2"
                val special = vocCatalog || vocProgress
                if (mode == null || (action == "push" && mode != "write")) code = "403 Forbidden"
                else if (parts[0] != "POST") code = "405 Method Not Allowed"
                else if (action !in (if(special) listOf("push","record","manifests") else listOf("push","pull"))) code = "404 Not Found"
                else if (action == "manifests" && (!vocProgress || mode != "read")) code = "403 Forbidden"
                else {
                    val n = headers["content-length"]?.toIntOrNull() ?: 0
                    if (n !in 1..65536 || headers.containsKey("transfer-encoding")) code = "400 Bad Request"
                    else try {
                        val bytes = ByteArray(n); java.io.DataInputStream(input).readFully(bytes)
                        val request = JSONObject(String(bytes,Charsets.UTF_8))
                        fun allowedRecord(collection: String, id: String): Boolean {
                            if(!special) return true
                            val root = if(vocCatalog) "catalog" else if(mode=="write") "p_$device" else ""
                            return if(vocProgress && mode=="read") {
                                collection in listOf("manifest","chunk") && id.matches(Regex("p_[A-Za-z0-9_-]{1,98}"))
                            } else if(collection=="manifest") id==root
                            else collection=="chunk" && id.startsWith(root+"_") && id.removePrefix(root+"_").matches(Regex("[0-9a-f]{48}"))
                        }
                        if(action=="push" && special) {
                            val items = request.getJSONArray("changes")
                            require(items.length() in 1..50)
                            for(i in 0 until items.length()) {
                                val item=items.getJSONObject(i)
                                if(!allowedRecord(item.getString("collection"),item.getString("recordId")) || item.optBoolean("deleted",false) || (item.getString("collection")=="chunk" && item.getLong("baseRevision")!=0L)) {
                                    code="403 Forbidden"; break
                                }
                            }
                            if(code!="403 Forbidden") { json=data.push(device,app,scope,request); code="201 Created" }
                        } else if(action=="record") {
                            val collection=request.getString("collection"); val id=request.getString("recordId")
                            if(!allowedRecord(collection,id)) code="403 Forbidden"
                            else { json=data.currentRecord(app,scope,collection,id); code="201 Created" }
                        } else if(action=="manifests") {
                            json=data.manifestIds(app,scope,request.getString("after")); code="201 Created"
                        } else {
                            json=if(action=="push") data.push(device,app,scope,request) else data.pull(app,scope,request.getLong("cursor"))
                            code="201 Created"
                        }
                    } catch (e: org.json.JSONException) { code = "400 Bad Request"; json.put("detail", e.message ?: "Invalid JSON") } catch (e: IllegalArgumentException) { code = "400 Bad Request"; json.put("detail", e.message ?: "Invalid request") }
                }
            }
        } else if (path.startsWith("/api/v1/data/")) {
            val segments = path.removePrefix("/api/v1/data/").split('/')
            val token = headers["authorization"]?.removePrefix("Bearer ") ?: ""
            val device = security.device(token)?.optString("id")
            if (segments.size != 2 || segments.any { !it.matches(Regex("[A-Za-z0-9_-]{1,100}")) }) code = "400 Bad Request"
            else if (device == null || !security.authorized(token, segments[0])) code = "403 Forbidden"
            else {
                val (app, scope) = segments
                val mode = data.mode(device, app, scope)
                if ((app=="voc_wizard" && scope in listOf("vw_catalog_v2","vw_progress_v2")) || mode == null || (parts[0] == "POST" && mode != "write")) code = "403 Forbidden"
                else if (parts[0] == "GET") { json.put("records", data.records(app,scope)); code = "200 OK" }
                else if (parts[0] == "POST") {
                    val n = headers["content-length"]?.toIntOrNull() ?: 0
                    if (n !in 1..65536 || headers.containsKey("transfer-encoding")) code = "400 Bad Request"
                    else try {
                        val bytes = ByteArray(n); java.io.DataInputStream(input).readFully(bytes)
                        val saved = data.put(device,app,scope,JSONObject(String(bytes,Charsets.UTF_8)))
                        if (saved == null) code = "409 Conflict" else { json = saved; code = "201 Created" }
                    } catch (e: org.json.JSONException) { code = "400 Bad Request"; json.put("detail", e.message ?: "Invalid JSON") } catch (e: IllegalArgumentException) { code = "400 Bad Request"; json.put("detail", e.message ?: "Invalid request") }
                } else code = "405 Method Not Allowed"
            }
        } else if (parts[0] == "GET" && path.startsWith("/api/v1/access/")) {
            val app = path.substringAfterLast('/')
            code = if (security.authorized(headers["authorization"]?.removePrefix("Bearer ") ?: "", app)) "200 OK" else "403 Forbidden"
        }
        if (code.startsWith("200")) {
            json.put("status", "ok").put("name", "Family Sync Hub").put("version", "0.3.8")
            if (path.endsWith("status")) {
                if (demo) json.put("uptime", (android.os.SystemClock.elapsedRealtime() - started)/1000).put("requests", demoRequests.get())
                else json.put("uptime", HubState.snapshot()["uptime"]).put("requests", HubState.requests.get())
            }
        } else if (!code.startsWith("201")) json.put("error", code)
        val body = json.toString().toByteArray(Charsets.UTF_8)
        val output = client.getOutputStream()
        output.write("HTTP/1.1 $code\r\nContent-Type: application/json\r\nContent-Length: ${body.size}\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n".toByteArray(Charsets.US_ASCII)); output.write(body); output.flush()
    }
    fun awaitClosed(): Boolean = workers.awaitTermination(5, TimeUnit.SECONDS)
    fun close() { try { socket.close() } catch (_: Exception) {}; workers.shutdownNow(); clients.forEach { try { it.close() } catch (_: Exception) {} }; clients.clear() }
}

