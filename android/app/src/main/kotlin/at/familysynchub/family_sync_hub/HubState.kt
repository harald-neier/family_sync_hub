package at.familysynchub.family_sync_hub

import android.os.SystemClock
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.atomic.AtomicLong

object HubState {
    @Volatile var running = false
    @Volatile var ip = ""
    @Volatile var discovery = "Aus"
    @Volatile var error = ""
    @Volatile var started = 0L
    val requests = AtomicLong()
    private val events = ArrayDeque<String>()
    @Synchronized fun log(message: String) {
        events.addFirst("${SimpleDateFormat("HH:mm:ss", Locale.GERMANY).format(Date())}  $message")
        while (events.size > 100) events.removeLast()
    }
    @Synchronized fun snapshot(): Map<String, Any> = mapOf(
        "running" to running, "ip" to ip, "discovery" to discovery, "error" to error,
        "uptime" to if (running) (SystemClock.elapsedRealtime() - started)/1000 else 0L,
        "requests" to requests.get(), "events" to events.toList()
    )
}
