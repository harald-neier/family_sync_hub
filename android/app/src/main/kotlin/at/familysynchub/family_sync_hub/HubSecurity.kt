package at.familysynchub.family_sync_hub

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyStore
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.UUID
import javax.net.ssl.*
import javax.security.auth.x500.X500Principal
import org.json.JSONObject
import java.util.Date

class HubSecurity(context: Context) {
    private val prefs = context.getSharedPreferences("hub_security", Context.MODE_PRIVATE)
    companion object {
        private val lock = Any()
        private var code = ""
        private var expires = 0L
        private const val alias = "family-hub-tls-ec-v1"
        private fun random() = ByteArray(32).also { SecureRandom().nextBytes(it) }.joinToString("") { "%02x".format(it.toInt() and 255) }
        private fun hash(s: ByteArray) = MessageDigest.getInstance("SHA-256").digest(s).joinToString("") { "%02x".format(it.toInt() and 255) }
    }
    private fun store(): KeyStore = synchronized(lock) {
        KeyStore.getInstance("AndroidKeyStore").apply {
            load(null)
            if (!containsAlias(alias)) {
                KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore").apply {
    initialize(
        KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_SIGN
        )
            .setAlgorithmParameterSpec(
                java.security.spec.ECGenParameterSpec("secp256r1")
            )
            .setDigests(
                KeyProperties.DIGEST_NONE,
                KeyProperties.DIGEST_SHA256,
                KeyProperties.DIGEST_SHA384,
                KeyProperties.DIGEST_SHA512
            )
            .setCertificateSubject(X500Principal("CN=Family Sync Hub"))
            .setCertificateNotAfter(
                Date(System.currentTimeMillis() + 315360000000L)
            )
            .build()
    )
    generateKeyPair()
}
            }
        }
    }
    fun socket(): SSLServerSocket {
        val km = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm())
        km.init(store(), null)
        return SSLContext.getInstance("TLS").apply { init(km.keyManagers, null, null) }.serverSocketFactory.createServerSocket() as SSLServerSocket
    }
    private fun id(): String = synchronized(lock) { prefs.getString("id", null) ?: UUID.randomUUID().toString().also { check(prefs.edit().putString("id", it).commit()) } }
    private fun devices() = JSONObject(prefs.getString("devices", "{}")!!)
    private fun save(d: JSONObject) { check(prefs.edit().putString("devices", d.toString()).commit()) }
    fun pairing(): String = synchronized(lock) {
        check(HubState.running && HubState.ip.isNotEmpty())
        code = random(); expires = android.os.SystemClock.elapsedRealtime() + 300000
        JSONObject().put("hubId", id()).put("host", HubState.ip).put("port", 8765).put("pin", hash(store().getCertificate(alias).encoded)).put("code", code).toString()
    }
    fun pair(secret: String, name: String, app: String, data: HubData): JSONObject? = synchronized(lock) {
        if (code.isEmpty() || android.os.SystemClock.elapsedRealtime() > expires || !MessageDigest.isEqual(code.toByteArray(), secret.toByteArray())) return@synchronized null
        if (name.isBlank() || name.length > 80) return@synchronized null
        if (app.isNotEmpty() && !app.matches(Regex("[A-Za-z0-9_-]{1,100}"))) return@synchronized null
        val d = devices(); val deviceId = UUID.randomUUID().toString(); val token = random()
        d.put(deviceId, JSONObject().put("name", name).put("hash", hash(token.toByteArray())).put("apps", app).put("boundApp", app))
        if (app in listOf("kuehlschrank", "kuechenzauber")) data.grant(deviceId, app, "shared", "write")
        save(d); code = ""; HubState.log("Gerät gekoppelt")
        JSONObject().put("id", deviceId).put("token", token)
    }
    fun device(token: String): JSONObject? = synchronized(lock) {
        if (token.isEmpty()) return@synchronized null
        val d = devices(); val h = hash(token.toByteArray())
        val key = d.keys().asSequence().firstOrNull { MessageDigest.isEqual(h.toByteArray(), d.getJSONObject(it).getString("hash").toByteArray()) } ?: return@synchronized null
        val v = d.getJSONObject(key)
        JSONObject().put("id", key).put("hubId", id()).put("apps", v.getString("apps"))
    }
    fun authorized(token: String, app: String): Boolean = synchronized(lock) {
        if (token.isEmpty() || app.isEmpty()) return@synchronized false
        val d = devices(); val h = hash(token.toByteArray())
        d.keys().asSequence().any { val v = d.getJSONObject(it); MessageDigest.isEqual(h.toByteArray(), v.getString("hash").toByteArray()) && app in v.getString("apps").split(',') }
    }
    fun revoke(id: String) = synchronized(lock) { val d = devices(); d.remove(id); save(d) }
    fun permissions(id: String, apps: String) = synchronized(lock) { val d = devices(); val v = d.getJSONObject(id); require(v.optString("boundApp").isEmpty()) { "App-gebundene Kopplung" }; v.put("apps", apps); save(d) }
    fun snapshot(): Map<String, Any> = synchronized(lock) {
        val d = devices(); mapOf("hubId" to id(), "devices" to d.keys().asSequence().map { val v = d.getJSONObject(it); mapOf("id" to it, "name" to v.getString("name"), "apps" to v.getString("apps"), "boundApp" to v.optString("boundApp")) }.toList())
    }
}


