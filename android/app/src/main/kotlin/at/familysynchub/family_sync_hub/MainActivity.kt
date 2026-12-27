package at.familysynchub.family_sync_hub

import android.Manifest
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val demoExecutor = Executors.newSingleThreadExecutor()
    private val demo by lazy { HubDemo(applicationContext) }
    private var demoChannel: MethodChannel? = null

    override fun onDestroy() {
        demoChannel?.setMethodCallHandler(null)
        demoExecutor.execute {
            try { demo.close() } catch (e: Exception) {
                android.util.Log.w("FamilySyncHub", "Demo cleanup failed", e)
            }
        }
        demoExecutor.shutdown()
        super.onDestroy()
    }

    override fun onResume() {
        super.onResume()
        if (HubService.desired(this) && !HubState.running) {
            try {
                val intent = Intent(this, HubService::class.java).setAction("RESUME_RESTART")
                if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
                HubState.log("Wiederanlauf beim Öffnen angefordert")
            } catch (e: Exception) {
                android.util.Log.w("FamilySyncHub", "Resume restart failed", e)
                HubState.log("Wiederanlauf fehlgeschlagen: ${e.javaClass.simpleName}")
            }
        }
    }
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        demoChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "family_sync_hub/demo").also { channel ->
            channel.setMethodCallHandler { call, result ->
                demoExecutor.execute {
                    try {
                        val value: Any? = when (call.method) {
                            "start" -> demo.start()
                            "pairing" -> demo.pairing()
                            "readOnly" -> { demo.setReadOnly(call.arguments as String); null }
                            "stop" -> { demo.close(); null }
                            else -> { runOnUiThread { result.notImplemented() }; return@execute }
                        }
                        runOnUiThread { result.success(value) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("DEMO", e.message ?: e.javaClass.simpleName, null) }
                    }
                }
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "family_sync_hub/control").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> {
                        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 101)
                        }
                        HubService.setDesired(this, true)
                        val intent = Intent(this, HubService::class.java)
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
                        result.success(null)
                    }
                    "stop" -> { HubService.setDesired(this, false); stopService(Intent(this, HubService::class.java)); result.success(null) }
                    "pairing" -> result.success(HubSecurity(this).pairing())
                    "revoke" -> { HubSecurity(this).revoke(call.arguments as String); result.success(null) }
                    "permissions" -> { HubSecurity(this).permissions(call.argument<String>("id")!!, call.argument<String>("apps")!!); result.success(null) }
                    "vocRole" -> {
                        val id = call.argument<String>("id")!!
                        val role = call.argument<String>("role")!!
                        val devices = HubSecurity(this).snapshot()["devices"] as List<*>
                        require(devices.any { it is Map<*,*> && it["id"] == id && (it["apps"] as String).split(',').contains("voc_wizard") })
                        HubData(this).use { it.vocRole(id,role) }
                        result.success(null)
                    }
                    "scopeGrants" -> result.success(HubData(this).use { it.grants(call.arguments as String) })
                    "scopeGrant" -> {
                        HubData(this).use { it.grant(call.argument<String>("id")!!, call.argument<String>("app")!!, call.argument<String>("scope")!!, call.argument<String>("mode")!!) }
                        result.success(null)
                    }
                    "status" -> result.success(HubState.snapshot() + HubSecurity(this).snapshot() + ("batteryExempt" to getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName)))
                    "battery" -> { startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("HUB", e.message, null) }
        }
    }
}
