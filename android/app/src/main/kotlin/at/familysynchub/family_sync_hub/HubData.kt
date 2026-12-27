package at.familysynchub.family_sync_hub

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.content.ContentValues
import org.json.JSONObject
import org.json.JSONArray

/** Local durable storage. All remote access must pass the scope ACL. */
class HubData(context: Context, internal val inMemory: Boolean = false) : SQLiteOpenHelper(context.applicationContext, if (inMemory) null else "family_sync.db", null, 2) {
    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE scopes(app TEXT NOT NULL, scope TEXT NOT NULL, PRIMARY KEY(app,scope))")
        db.execSQL("CREATE TABLE grants(device TEXT NOT NULL, app TEXT NOT NULL, scope TEXT NOT NULL, mode TEXT NOT NULL CHECK(mode IN ('read','write')), PRIMARY KEY(device,app,scope))")
        db.execSQL("CREATE TABLE records(app TEXT NOT NULL, scope TEXT NOT NULL, collection TEXT NOT NULL, record_id TEXT NOT NULL, revision INTEGER NOT NULL, updated_at INTEGER NOT NULL, updated_by TEXT NOT NULL, deleted INTEGER NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(app,scope,collection,record_id))")
        createSync(db)
    }
    private fun createSync(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE changes(seq INTEGER PRIMARY KEY AUTOINCREMENT, app TEXT NOT NULL, scope TEXT NOT NULL, collection TEXT NOT NULL, record_id TEXT NOT NULL, revision INTEGER NOT NULL, updated_at INTEGER NOT NULL, updated_by TEXT NOT NULL, deleted INTEGER NOT NULL, payload TEXT NOT NULL)")
        db.execSQL("CREATE INDEX changes_scope ON changes(app,scope,seq)")
        db.execSQL("CREATE TABLE receipts(device TEXT NOT NULL, app TEXT NOT NULL, scope TEXT NOT NULL, change_id TEXT NOT NULL, request TEXT NOT NULL, result TEXT NOT NULL, PRIMARY KEY(device,app,scope,change_id))")
        db.execSQL("INSERT INTO changes(app,scope,collection,record_id,revision,updated_at,updated_by,deleted,payload) SELECT app,scope,collection,record_id,revision,updated_at,updated_by,deleted,payload FROM records")
    }
    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
        require(oldVersion == 1 && newVersion == 2)
        createSync(db)
    }
    fun pull(app: String, scope: String, cursor: Long): JSONObject {
        require(cursor >= 0)
        val changes = JSONArray(); var next = cursor; var more = false
        readableDatabase.rawQuery("SELECT seq,collection,record_id,revision,updated_at,updated_by,deleted,payload FROM changes WHERE app=? AND scope=? AND seq>? ORDER BY seq LIMIT 51", arrayOf(app,scope,cursor.toString())).use { c ->
            while(c.moveToNext()) {
                if(changes.length() == 50) { more = true; break }
                next = c.getLong(0)
                changes.put(JSONObject().put("cursor",next).put("collection",c.getString(1)).put("recordId",c.getString(2)).put("revision",c.getLong(3)).put("updatedAt",c.getLong(4)).put("updatedBy",c.getString(5)).put("deleted",c.getInt(6)!=0).put("payload",JSONObject(c.getString(7))))
            }
        }
        return JSONObject().put("changes",changes).put("nextCursor",next).put("hasMore",more)
    }
    fun push(device: String, app: String, scope: String, request: JSONObject): JSONObject {
        val items = request.getJSONArray("changes"); require(items.length() in 1..50)
        val db = writableDatabase; val results = JSONArray()
        db.beginTransaction()
        try {
            for(i in 0 until items.length()) {
                val item = items.getJSONObject(i); val id = item.getString("changeId"); valid(id)
                val previous = db.rawQuery("SELECT request,result FROM receipts WHERE device=? AND app=? AND scope=? AND change_id=?",arrayOf(device,app,scope,id)).use { c -> if(c.moveToFirst()) Pair(c.getString(0),c.getString(1)) else null }
                if(previous != null) {
                    require(previous.first == item.toString()) { "Change ID reused with different content" }
                    results.put(JSONObject(previous.second)); continue
                }
                val saved = put(device,app,scope,item)
                val result = (saved ?: JSONObject().put("recordId",item.getString("recordId"))).put("changeId",id).put("status",if(saved == null) "conflict" else "applied")
                db.execSQL("INSERT INTO receipts(device,app,scope,change_id,request,result) VALUES (?,?,?,?,?,?)",arrayOf(device,app,scope,id,item.toString(),result.toString()))
                results.put(result)
            }
            db.setTransactionSuccessful()
        } finally { db.endTransaction() }
        return JSONObject().put("results",results)
    }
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
    fun currentRecord(app: String, scope: String, collection: String, id: String): JSONObject {
        valid(collection); valid(id)
        val record = readableDatabase.rawQuery("SELECT revision,deleted,payload FROM records WHERE app=? AND scope=? AND collection=? AND record_id=?", arrayOf(app,scope,collection,id)).use { c ->
            if(c.moveToFirst()) JSONObject().put("collection",collection).put("recordId",id).put("revision",c.getLong(0)).put("deleted",c.getInt(1)!=0).put("payload",JSONObject(c.getString(2))) else null
        }
        return JSONObject().put("record",record ?: JSONObject.NULL)
    }
    fun manifestIds(app: String, scope: String, after: String): JSONObject {
        if(after.isNotEmpty()) valid(after)
        val ids = JSONArray(); var more = false
        readableDatabase.rawQuery("SELECT record_id FROM records WHERE app=? AND scope=? AND collection='manifest' AND deleted=0 AND record_id>? ORDER BY record_id LIMIT 51",arrayOf(app,scope,after)).use { c ->
            while(c.moveToNext()) { if(ids.length()==50) { more=true; break }; ids.put(c.getString(0)) }
        }
        return JSONObject().put("ids",ids).put("hasMore",more)
    }
    fun vocRole(device: String, role: String) {
        require(role in listOf("none","parent","learner"))
        val mode = when(role) { "parent" -> "read"; "learner" -> "write"; else -> "none" }
        val db = writableDatabase
        db.beginTransaction()
        try {
            // Role replaces earlier Voc Wizard grants, without touching other apps or data.
            db.delete("grants","device=? AND app=?",arrayOf(device,"voc_wizard"))
            grant(device,"voc_wizard","vw_catalog_v2",mode)
            grant(device,"voc_wizard","vw_progress_v2",mode)
            db.setTransactionSuccessful()
        } finally { db.endTransaction() }
    }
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
            if (base != revision) { db.setTransactionSuccessful(); return null }
            val now = System.currentTimeMillis()
            db.insertWithOnConflict("records",null,ContentValues().apply { put("app",app); put("scope",scope); put("collection",collection); put("record_id",id); put("revision",revision+1); put("updated_at",now); put("updated_by",device); put("deleted",if(deleted) 1 else 0); put("payload",payload.toString()) },SQLiteDatabase.CONFLICT_REPLACE).also { check(it != -1L) }
            db.execSQL("INSERT INTO changes(app,scope,collection,record_id,revision,updated_at,updated_by,deleted,payload) VALUES (?,?,?,?,?,?,?,?,?)",arrayOf(app,scope,collection,id,revision+1,now,device,if(deleted) 1 else 0,payload.toString()))
            db.setTransactionSuccessful()
            return JSONObject().put("recordId",id).put("revision",revision+1)
        } finally { db.endTransaction() }
    }
}
