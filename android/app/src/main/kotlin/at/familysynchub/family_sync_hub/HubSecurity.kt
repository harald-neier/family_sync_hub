package at.familysynchub.family_sync_hub

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.net.Socket
import java.security.Principal
import java.security.PrivateKey
import java.security.cert.X509Certificate
import java.security.KeyStore
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.UUID
import javax.net.ssl.*
import javax.security.auth.x500.X500Principal
import org.json.JSONObject
import java.util.Date

class HubSecurity(context: Context, internal val demo: Boolean = false) {
    // All real instances keep sharing the original persistent state and lock.
    // A demo instance has no reference to production preferences or pairing state.
    private val prefs = if (demo) null else context.getSharedPreferences("hub_security", Context.MODE_PRIVATE)
    private class PairingState { var code = ""; var expires = 0L }
    companion object {
        private val productionLock = Any()
        private val productionPairing = PairingState()
        private const val productionAlias = "family-hub-tls-ec-v1"
        private const val demoAlias = "family-hub-demo-tls-ec-v1"
        private fun random() = ByteArray(32).also { SecureRandom().nextBytes(it) }.joinToString("") { "%02x".format(it.toInt() and 255) }
        private fun hash(s: ByteArray) = MessageDigest.getInstance("SHA-256").digest(s).joinToString("") { "%02x".format(it.toInt() and 255) }
    }
    private val lock = if (demo) Any() else productionLock
    private val pairingState = if (demo) PairingState() else productionPairing
    private val alias = if (demo) demoAlias else productionAlias
    private val demoId = if (demo) UUID.randomUUID().toString() else ""
    private var demoDevices = JSONObject()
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
            .setCertificateSubject(X500Principal(if (demo) "CN=Family Sync Hub Demo" else "CN=Family Sync Hub"))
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
        // Explicitly restrict TLS to the intended alias, even with both keys
        // present in AndroidKeyStore. Do not select any other app key.
        val km = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm())
        km.init(store(), null)
        val delegate = km.keyManagers.filterIsInstance<X509KeyManager>().first()
        val manager = object : X509KeyManager {
            override fun getClientAliases(keyType: String?, issuers: Array<out Principal>?): Array<String>? = null
            override fun chooseClientAlias(keyType: Array<out String>?, issuers: Array<out Principal>?, socket: Socket?): String? = null
            override fun getServerAliases(keyType: String?, issuers: Array<out Principal>?): Array<String>? =
                delegate.getServerAliases(keyType, issuers)?.filter { it == alias }?.toTypedArray()?.takeIf { it.isNotEmpty() }
            override fun chooseServerAlias(keyType: String?, issuers: Array<out Principal>?, socket: Socket?): String? =
                getServerAliases(keyType, issuers)?.firstOrNull()
            override fun getCertificateChain(requested: String?): Array<X509Certificate>? =
                if (requested == alias) delegate.getCertificateChain(requested) else null
            override fun getPrivateKey(requested: String?): PrivateKey? =
                if (requested == alias) delegate.getPrivateKey(requested) else null
        }
        check(manager.getCertificateChain(alias)?.isNotEmpty() == true && manager.getPrivateKey(alias) != null)
        return SSLContext.getInstance("TLS").apply { init(arrayOf(manager), null, null) }.serverSocketFactory.createServerSocket() as SSLServerSocket
    }
    private fun id(): String = synchronized(lock) {
        if (demo) demoId else prefs!!.let { p ->
            p.getString("id", null) ?: UUID.randomUUID().toString().also { check(p.edit().putString("id", it).commit()) }
        }
    }
    private fun devices() = if (demo) JSONObject(demoDevices.toString()) else JSONObject(prefs!!.getString("devices", "{}")!!)
    private fun save(d: JSONObject) {
        if (demo) demoDevices = d else check(prefs!!.edit().putString("devices", d.toString()).commit())
    }
    private fun createPairing(host: String, port: Int): String {
        pairingState.code = random()
        pairingState.expires = android.os.SystemClock.elapsedRealtime() + 300000
        return JSONObject().put("hubId", id()).put("host", host).put("port", port)
            .put("pin", hash(store().getCertificate(alias).encoded)).put("code", pairingState.code).toString()
    }
    fun pairing(): String = synchronized(lock) {
        check(!demo && HubState.running && HubState.ip.isNotEmpty())
        createPairing(HubState.ip, 8765)
    }
    fun demoPairing(port: Int): String = synchronized(lock) {
        check(demo && port in 1..65535)
        createPairing("127.0.0.1", port)
    }
    fun clearDemo() = synchronized(lock) {
        check(demo)
        pairingState.code = ""
        pairingState.expires = 0
        demoDevices = JSONObject()
        // Never load/create/delete the production TLS alias.
        KeyStore.getInstance("AndroidKeyStore").apply { load(null); if (containsAlias(alias)) deleteEntry(alias) }
    }
    fun pair(secret: String, name: String, app: String, data: HubData): JSONObject? = synchronized(lock) {
        if (pairingState.code.isEmpty() || android.os.SystemClock.elapsedRealtime() > pairingState.expires || !MessageDigest.isEqual(pairingState.code.toByteArray(), secret.toByteArray())) return@synchronized null
        if (name.isBlank() || name.length > 80) return@synchronized null
        if (app.isNotEmpty() && !app.matches(Regex("[A-Za-z0-9_-]{1,100}"))) return@synchronized null
        val d = devices(); val deviceId = UUID.randomUUID().toString(); val token = random()
        d.put(deviceId, JSONObject().put("name", name).put("hash", hash(token.toByteArray())).put("apps", app).put("boundApp", app))
        if (app in listOf("kuehlschrank", "kuechenzauber")) data.grant(deviceId, app, "shared", "write")
        save(d); pairingState.code = ""; if (!demo) HubState.log("Gerät gekoppelt")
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


