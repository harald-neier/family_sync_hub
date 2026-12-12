package at.familysynchub.family_sync_hub

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log

class HubUpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        val desired = HubService.desired(context)
        Log.i("FamilySyncHub", "Package replaced; desired=$desired")
        HubState.log("App-Update: gewünschter Betrieb=$desired")
        if (!desired) return
        try {
            val service = Intent(context, HubService::class.java).setAction("UPDATE_RESTART")
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(service) else context.startService(service)
            Log.i("FamilySyncHub", "Update restart requested")
        } catch (e: Exception) {
            Log.w("FamilySyncHub", "Update restart failed; manual start required", e)
            HubState.log("Update-Neustart fehlgeschlagen: ${e.javaClass.simpleName}")
        }
    }
}
