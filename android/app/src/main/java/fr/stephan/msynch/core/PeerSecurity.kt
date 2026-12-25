package fr.stephan.msynch.core

import java.io.IOException
import java.net.Socket
import java.security.MessageDigest
import java.security.Principal
import java.security.PrivateKey
import java.security.PublicKey
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.security.interfaces.ECPublicKey
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLEngine
import javax.net.ssl.SSLSocket
import javax.net.ssl.X509ExtendedKeyManager
import javax.net.ssl.X509ExtendedTrustManager

/**
 * Identité TLS d'un pair : empreinte = SHA-256 de la clé publique P-256 (X||Y, 64 octets),
 * identifiant MSYN = 60 premiers bits. Même calcul que sur le Mac (PeerSecurity.swift).
 * Aucune dépendance Android : testable sur la JVM.
 */
object PeerIdentity {
    private val ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789".toCharArray()
    private val ID_PATTERN = Regex("MSYN-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}")

    fun fingerprint(rawPublicKey: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(rawPublicKey).joinToString("") { "%02x".format(it) }

    fun fingerprint(key: PublicKey): String? {
        val ec = key as? ECPublicKey ?: return null
        if (ec.params.curve.field.fieldSize != 256) return null
        fun fixed(bytes: ByteArray): ByteArray {
            val out = ByteArray(32)
            val n = minOf(32, bytes.size)
            System.arraycopy(bytes, bytes.size - n, out, 32 - n, n)
            return out
        }
        return fingerprint(fixed(ec.w.affineX.toByteArray()) + fixed(ec.w.affineY.toByteArray()))
    }

    fun deviceId(fingerprint: String): String {
        val s = (0 until 12).joinToString("") {
            ALPHABET[fingerprint.substring(it * 2, it * 2 + 2).toInt(16) % ALPHABET.size].toString()
        }
        return "MSYN-${s.substring(0, 4)}-${s.substring(4, 8)}-${s.substring(8, 12)}"
    }

    fun isValidDeviceId(id: String): Boolean = ID_PATTERN.matches(id)

    /**
     * Identifiant du pair s'il est autorisé, sinon null. [allowed] : identifiant -> empreinte épinglée
     * (vide = épinglage par l'identifiant saisi). Un appareil dissocié est toujours refusé.
     */
    fun authorizedId(fingerprint: String, allowed: Map<String, String>, revoked: Set<String>): String? {
        val id = deviceId(fingerprint)
        if (id in revoked || fingerprint in revoked) return null
        val pin = allowed[id]?.lowercase() ?: return null
        return if (pin.isEmpty() || (pin.length >= 32 && fingerprint.startsWith(pin))) id else null
    }
}

/** TLS 1.3 à authentification mutuelle par certificats auto-signés épinglés. */
class PeerTls(
    privateKey: PrivateKey,
    certificate: X509Certificate,
    private val accept: (fingerprint: String) -> Boolean
) {
    private val context: SSLContext = SSLContext.getInstance("TLSv1.3").apply {
        init(arrayOf(Keys(privateKey, certificate)), arrayOf(Trust()), null)
    }

    /**
     * Négocie TLS sur un socket déjà connecté et renvoie (socket chiffré, empreinte du pair).
     * Échoue avant toute donnée applicative si le pair n'est pas autorisé.
     */
    fun secure(raw: Socket, asServer: Boolean, timeoutMs: Int = 10_000): Pair<SSLSocket, String> {
        raw.soTimeout = timeoutMs
        val ssl = context.socketFactory.createSocket(raw, raw.inetAddress.hostAddress, raw.port, true) as SSLSocket
        try {
            ssl.useClientMode = !asServer
            if (asServer) ssl.needClientAuth = true
            ssl.enabledProtocols = arrayOf("TLSv1.3")
            ssl.startHandshake()
            val leaf = ssl.session.peerCertificates.firstOrNull() as? X509Certificate
                ?: throw IOException("pair sans certificat")
            val fingerprint = PeerIdentity.fingerprint(leaf.publicKey)
            if (fingerprint == null || !accept(fingerprint)) throw IOException("pair non autorisé")
            return ssl to fingerprint
        } catch (e: Exception) {
            runCatching { ssl.close() }
            throw e
        }
    }

    private class Keys(private val key: PrivateKey, private val certificate: X509Certificate) : X509ExtendedKeyManager() {
        private val alias = "msynch"
        override fun getClientAliases(keyType: String?, issuers: Array<out Principal>?) = arrayOf(alias)
        override fun getServerAliases(keyType: String?, issuers: Array<out Principal>?) = arrayOf(alias)
        override fun chooseClientAlias(keyType: Array<out String>?, issuers: Array<out Principal>?, socket: Socket?) = alias
        override fun chooseServerAlias(keyType: String?, issuers: Array<out Principal>?, socket: Socket?) =
            if (keyType != null && keyType.startsWith("EC")) alias else null
        override fun chooseEngineClientAlias(keyType: Array<out String>?, issuers: Array<out Principal>?, engine: SSLEngine?) = alias
        override fun chooseEngineServerAlias(keyType: String?, issuers: Array<out Principal>?, engine: SSLEngine?) = alias
        override fun getCertificateChain(a: String?) = arrayOf(certificate)
        override fun getPrivateKey(a: String?) = key
    }

    /** Pas d'autorité de certification : seule la clé publique épinglée compte. */
    private inner class Trust : X509ExtendedTrustManager() {
        private fun check(chain: Array<out X509Certificate>?) {
            val fingerprint = chain?.firstOrNull()?.publicKey?.let { PeerIdentity.fingerprint(it) }
            if (fingerprint == null || !accept(fingerprint)) throw CertificateException("pair non autorisé")
        }
        override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) = check(chain)
        override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) = check(chain)
        override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?, socket: Socket?) = check(chain)
        override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?, socket: Socket?) = check(chain)
        override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?, engine: SSLEngine?) = check(chain)
        override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?, engine: SSLEngine?) = check(chain)
        override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
    }
}
