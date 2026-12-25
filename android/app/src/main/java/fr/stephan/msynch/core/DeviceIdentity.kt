package fr.stephan.msynch.core

import android.net.Uri
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.cert.X509Certificate
import java.security.spec.ECGenParameterSpec
import javax.security.auth.x500.X500Principal

data class PairingUri(
    val deviceId: String,
    val fingerprint: String,
    val name: String,
    val host: String?,
    val port: Int,
    val token: String = ""
)

/** Clé P-256 propre à cet appareil, gardée dans le Keystore Android (non exportable). */
class DeviceIdentity {
    val privateKey: PrivateKey
    val certificate: X509Certificate
    val deviceId: String
    val fingerprint: String
    val defaultName: String = Build.MODEL.ifBlank { "Huion X50" }

    init {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (!store.containsAlias(ALIAS)) {
            KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore").apply {
                initialize(
                    KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY)
                        .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                        // DIGEST_NONE : TLS signe une empreinte déjà calculée
                        .setDigests(
                            KeyProperties.DIGEST_NONE,
                            KeyProperties.DIGEST_SHA256,
                            KeyProperties.DIGEST_SHA384,
                            KeyProperties.DIGEST_SHA512
                        )
                        .setCertificateSubject(X500Principal("CN=mSYNCH"))
                        .build()
                )
                generateKeyPair()
            }
        }
        privateKey = store.getKey(ALIAS, null) as PrivateKey
        certificate = store.getCertificate(ALIAS) as X509Certificate
        fingerprint = requireNotNull(PeerIdentity.fingerprint(certificate.publicKey))
        deviceId = PeerIdentity.deviceId(fingerprint)
    }

    companion object {
        private const val ALIAS = "msynch_identity"

        fun parsePairingUri(raw: String): PairingUri? {
            val trimmed = raw.trim()
            val uri = runCatching { Uri.parse(trimmed) }.getOrNull() ?: return null
            if (uri.scheme != "msynch" || uri.host != "pair") return null
            val id = uri.getQueryParameter("id")?.takeIf { it.isNotBlank() } ?: return null
            val fp = uri.getQueryParameter("fp") ?: ""
            val name = uri.getQueryParameter("name") ?: id
            val host = uri.getQueryParameter("host")
            val port = uri.getQueryParameter("port")?.toIntOrNull() ?: 22840
            return PairingUri(id, fp, name, host, port, uri.getQueryParameter("token") ?: "")
        }
    }
}
