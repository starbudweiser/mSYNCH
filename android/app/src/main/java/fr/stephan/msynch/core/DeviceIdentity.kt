package fr.stephan.msynch.core

import android.content.Context
import android.net.Uri
import android.os.Build
import java.security.MessageDigest
import java.security.SecureRandom

data class PairingUri(
    val deviceId: String,
    val fingerprint: String,
    val name: String,
    val host: String?,
    val port: Int
)

class DeviceIdentity(context: Context) {
    private val prefs = context.getSharedPreferences("msynch_identity", Context.MODE_PRIVATE)
    val deviceId: String
    val fingerprint: String
    val defaultName: String = Build.MODEL.ifBlank { "Huion X50" }

    init {
        val savedId = prefs.getString("device_id", null)
        val savedFp = prefs.getString("fingerprint", null)
        if (savedId != null && savedFp != null) {
            deviceId = savedId
            fingerprint = savedFp
        } else {
            val seed = ByteArray(32).apply { SecureRandom().nextBytes(this) }
            val hash = MessageDigest.getInstance("SHA-256").digest(seed)
            fingerprint = hash.joinToString("") { "%02x".format(it) }
            deviceId = formatDeviceId(hash)
            prefs.edit()
                .putString("device_id", deviceId)
                .putString("fingerprint", fingerprint)
                .apply()
        }
    }

    companion object {
        private val ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789".toCharArray()

        fun formatDeviceId(hash: ByteArray): String {
            val sb = StringBuilder()
            for (i in 0 until minOf(12, hash.size)) {
                val idx = (hash[i].toInt() and 0xFF) % ALPHABET.size
                sb.append(ALPHABET[idx])
            }
            val s = sb.toString()
            return "MSYN-${s.substring(0, 4)}-${s.substring(4, 8)}-${s.substring(8, 12)}"
        }

        fun parsePairingUri(raw: String): PairingUri? {
            val trimmed = raw.trim()
            val uri = runCatching { Uri.parse(trimmed) }.getOrNull() ?: return null
            if (uri.scheme != "msynch" || uri.host != "pair") return null
            val id = uri.getQueryParameter("id")?.takeIf { it.isNotBlank() } ?: return null
            val fp = uri.getQueryParameter("fp") ?: ""
            val name = uri.getQueryParameter("name") ?: id
            val host = uri.getQueryParameter("host")
            val port = uri.getQueryParameter("port")?.toIntOrNull() ?: 22840
            return PairingUri(id, fp, name, host, port)
        }
    }
}
