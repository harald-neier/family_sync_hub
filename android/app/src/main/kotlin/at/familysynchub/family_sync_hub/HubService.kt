package at.familysynchub.family_sync_hub

import android.app.*
import android.content.Intent
import android.net.*
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.*
import java.net.Inet4Address

class HubService : Service() {
    companion object {
        fun desired(context: android.content.Context): Boolean = context.getSharedPreferences("hub_lifecycle", MODE_PRIVATE).getBoolean("enabled", false)
        fun setDesired(context: android.content.Context, enabled: Boolean) {
            context.getSharedPreferences("hub_lifecycle", MODE_PRIVATE).edit().putBoolean("enabled", enabled).commit()
        }
    }
    private val handler = Handler(Looper.getMainLooper())
    private lateinit var data: HubData
    private var server: HubHttpServer? = null
    private var registration: NsdManager.RegistrationListener? = null
    private lateinit var cm: ConnectivityManager
    private lateinit var nsd: NsdManager
    private var active = false
    private val tick = object : Runnable {
        override fun run() { if (active) { refresh(); handler.postDelayed(this, 3000) } }
    }
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onCreate() {
        super.onCreate()
        data = HubData(this)
        cm = getSystemService(ConnectivityManager::class.java)
        nsd = getSystemService(NsdManager::class.java)
    }
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        android.util.Log.i("FamilySyncHub", "Service start action=${intent?.action}, desired=${desired(this)}")
        if (intent?.action == "STOP") { setDesired(this, false); stopSelf(); return START_NOT_STICKY }
        if ((intent == null || intent.action in listOf("UPDATE_RESTART", "RESUME_RESTART")) && !desired(this)) { stopSelf(); return START_NOT_STICKY }
        if (active) return START_STICKY
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) nm.createNotificationChannel(NotificationChannel("hub", "Family Sync Hub", NotificationManager.IMPORTANCE_LOW))
        val stop = PendingIntent.getService(this, 1, Intent(this, HubService::class.java).setAction("STOP"), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val open = PendingIntent.getActivity(this, 2, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, "hub") else Notification.Builder(this)
        startForeground(8765, builder.setSmallIcon(android.R.drawable.stat_notify_sync).setContentTitle("Family Sync Hub").setContentText("Lokaler WLAN-Dienst aktiv").setOngoing(true).setContentIntent(open).addAction(Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel, "Stoppen", stop).build()).build())
        setDesired(this, true)
        active = true
        HubState.running = true
        HubState.started = SystemClock.elapsedRealtime()
        HubState.requests.set(0)
        HubState.log("Dienst gestartet")
        handler.post(tick)
        return START_STICKY
    }
    private fun refresh() {
        try {
            val address = cm.allNetworks.asSequence().filter { cm.getNetworkCapabilities(it)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true }
                .flatMap { (cm.getLinkProperties(it)?.linkAddresses ?: emptyList()).asSequence() }
                .map { it.address }.filterIsInstance<Inet4Address>().firstOrNull { !it.isLoopbackAddress }
            val ip = address?.hostAddress ?: ""
            if (ip == HubState.ip && server != null) return
            if (ip.isEmpty() && server == null) { HubState.error = "Warte auf WLAN"; return }
            closeNetwork()
            if (address == null) { HubState.error = "Warte auf WLAN"; return }
            server = HubHttpServer(address, HubSecurity(this), data).also { it.start() }
            HubState.ip = ip
            HubState.error = ""
            HubState.log("HTTPS erreichbar: $ip:8765")
            advertise()
        } catch (e: Exception) { closeNetwork(); HubState.error = e.message ?: "Netzwerkfehler"; HubState.log(HubState.error) }
    }
    private fun advertise() {
        val listener = object : NsdManager.RegistrationListener {
            override fun onServiceRegistered(info: NsdServiceInfo) { if (registration === this) { HubState.discovery = info.serviceName; HubState.log("mDNS registriert") } }
            override fun onRegistrationFailed(info: NsdServiceInfo, code: Int) { if (registration === this) { HubState.discovery = "Fehler $code"; HubState.log("mDNS Fehler $code") } }
            override fun onServiceUnregistered(info: NsdServiceInfo) {}
            override fun onUnregistrationFailed(info: NsdServiceInfo, code: Int) { HubState.log("mDNS Abmeldung: $code") }
        }
        registration = listener
        HubState.discovery = "Registrierung läuft"
        nsd.registerService(NsdServiceInfo().apply { serviceName = "Family Sync Hub"; serviceType = "_familysync._tcp."; port = 8765 }, NsdManager.PROTOCOL_DNS_SD, listener)
    }
    private fun closeNetwork() {
        val old = registration; registration = null
        if (old != null) try { nsd.unregisterService(old) } catch (_: Exception) {}
        server?.close(); server = null
        HubState.ip = ""; HubState.discovery = "Aus"
    }
    override fun onDestroy() {
        active = false; handler.removeCallbacks(tick); closeNetwork()
        HubState.running = false; HubState.error = ""; HubState.log("Dienst gestoppt")
        stopForeground(true); super.onDestroy()
    }
}
