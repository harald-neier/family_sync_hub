package at.familysynchub.family_sync_hub

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.content.ContentValues
import org.json.JSONObject
import org.json.JSONArray

/** Local durable storage. All remote access must pass the scope ACL. */
class HubData(context: Context) : SQLiteOpenHelper(context.applicationContext, "family_sync.db", null, 1) {
    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE scopes(app TEXT NOT NULL, scope TEXT NOT NULL, PRIMARY KEY(app,scope))")
        db.execSQL("CREATE TABLE grants(device TEXT NOT NULL, app TEXT NOT NULL, scope TEXT NOT NULL, mode TEXT NOT NULL CHECK(mode IN ('read','write')), PRIMARY KEY(device,app,scope))")
        db.execSQL("CREATE TABLE records(app TEXT NOT NULL, scope TEXT NOT NULL, collection TEXT NOT NULL, record_id TEXT NOT NULL, revision INTEGER NOT NULL, updated_at INTEGER NOT NULL, updated_by TEXT NOT NULL, deleted INTEGER NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(app,scope,collection,record_id))")
    }
    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) { error("Unsupported database upgrade") }
    private fun valid(s: String) = require(s.matches(Regex("[A-Za-z0-9_-]{1,100}")))
    fun grant(device: String, app: String, scope: String, mode: String) {
        valid(device); valid(app); valid(scope); require(mode in listOf("none","read","write"))
        val db = writableDatabase
        db.beginTransaction()
        try {
            if (mode == "none") db.delete("grants", "device=? AND app=? AND scope=?", arrayOf(device,app,scope))
            else {
                db.execSQL("INSERT OR IGNORE INTO scopes(app,scope) VALUES (?,?)", arrayOf(app,scope))
                db.insertWithOnConflict("grants", null, ContentValues().apply { put("device",device); put("app",app); put("scope",scope); put("mode",mode) }, SQLiteDatabase.CONFLICT_REPLACE)
            }
            db.setTransactionSuccessful()
        } finally { db.endTransaction() }
    }
    fun grants(device: String): List<Map<String,String>> = readableDatabase.rawQuery("SELECT app,scope,mode FROM grants WHERE device=? ORDER BY app,scope", arrayOf(device)).use { c ->
        buildList { while(c.moveToNext()) add(mapOf("app" to c.getString(0), "scope" to c.getString(1), "mode" to c.getString(2))) }
    }
    fun mode(device: String, app: String, scope: String): String? = readableDatabase.rawQuery("SELECT mode FROM grants WHERE device=? AND app=? AND scope=?", arrayOf(device,app,scope)).use { if(it.moveToFirst()) it.getString(0) else null }
    fun records(app: String, scope: String): JSONArray = readableDatabase.rawQuery("SELECT collection,record_id,revision,updated_at,updated_by,deleted,payload FROM records WHERE app=? AND scope=? ORDER BY collection,record_id LIMIT 100", arrayOf(app,scope)).use { c ->
        JSONArray().apply { while(c.moveToNext()) put(JSONObject().put("collection",c.getString(0)).put("recordId",c.getString(1)).put("revision",c.getLong(2)).put("updatedAt",c.getLong(3)).put("updatedBy",c.getString(4)).put("deleted",c.getInt(5)!=0).put("payload",JSONObject(c.getString(6)))) }
    }
    fun put(device: String, app: String, scope: String, request: JSONObject): JSONObject? {
        val collection = request.getString("collection"); val id = request.getString("recordId"); valid(collection); valid(id)
        val base = request.getLong("baseRevision"); require(base >= 0)
        val payload = request.getJSONObject("payload"); val deleted = request.optBoolean("deleted",false)
        val db = writableDatabase; db.beginTransaction()
        try {
            val revision = db.rawQuery("SELECT revision FROM records WHERE app=? AND scope=? AND collection=? AND record_id=?",arrayOf(app,scope,collection,id)).use { if(it.moveToFirst()) it.getLong(0) else 0L }
            if (base != revision) return null
            val now = System.currentTimeMillis()
            db.insertWithOnConflict("records",null,ContentValues().apply { put("app",app); put("scope",scope); put("collection",collection); put("record_id",id); put("revision",revision+1); put("updated_at",now); put("updated_by",device); put("deleted",if(deleted) 1 else 0); put("payload",payload.toString()) },SQLiteDatabase.CONFLICT_REPLACE).also { check(it != -1L) }
            db.setTransactionSuccessful()
            return JSONObject().put("recordId",id).put("revision",revision+1)
        } finally { db.endTransaction() }
    }
}
