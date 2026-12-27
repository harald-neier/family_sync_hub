package at.familysynchub.family_sync_hub

import android.content.Context
import java.net.InetAddress

/** Only owned by the demo channel. No service, mDNS or persistent database. */
class HubDemo(private val context: Context) {
    private var security: HubSecurity? = null
    private var data: HubData? = null
    private var server: HubHttpServer? = null

    // All methods run on the same dedicated executor in MainActivity.
    fun start(): String {
        close()
        try {
            val sec = HubSecurity(context, demo = true)
            security = sec
            // Clear a demo-only key that might remain after a forced process kill.
            sec.clearDemo()
            val db = HubData(context, inMemory = true)
            data = db
            val http = HubHttpServer(InetAddress.getByName("127.0.0.1"), sec, db, port = 0, demo = true)
            server = http
            http.start()
            check(http.boundPort != 8765) { "Demo port overlaps production port" }
            return pairing()
        } catch (e: Exception) {
            try { close() } catch (cleanup: Exception) { e.addSuppressed(cleanup) }
            throw e
        }
    }

    fun pairing(): String {
        val port = checkNotNull(server).boundPort
        return checkNotNull(security).demoPairing(port)
    }

    fun setReadOnly(id: String) {
        val sec = checkNotNull(security)
        val devices = sec.snapshot()["devices"] as List<*>
        require(devices.any { it is Map<*, *> && it["id"] == id && it["boundApp"] == "kuechenzauber" })
        checkNotNull(data).grant(id, "kuechenzauber", "shared", "read")
    }

    fun close() {
        val http = server
        val db = data
        val sec = security
        server = null; data = null; security = null
        try {
            http?.close()
            http?.awaitClosed()
        } finally {
            try { db?.close() } finally { sec?.clearDemo() }
        }
    }
}
