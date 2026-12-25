package fr.stephan.msynch

import fr.stephan.msynch.core.FolderIndexer
import fr.stephan.msynch.core.PeerIdentity
import fr.stephan.msynch.core.PeerTls
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.nio.file.Files
import java.security.KeyStore
import java.security.PrivateKey
import java.security.cert.X509Certificate
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLContext

class SecurityTest {
    @get:Rule val tmp = TemporaryFolder()

    private class Device(val key: PrivateKey, val certificate: X509Certificate) {
        val fingerprint = PeerIdentity.fingerprint(certificate.publicKey)!!
        val id = PeerIdentity.deviceId(fingerprint)
    }

    private fun device(name: String): Device {
        val file = File(tmp.root, "$name.p12")
        val keytool = File(System.getProperty("java.home"), "bin/keytool").path
        val code = ProcessBuilder(
            keytool, "-genkeypair", "-keyalg", "EC", "-groupname", "secp256r1", "-alias", "k", "-dname", "CN=$name",
            "-validity", "3650", "-storetype", "PKCS12", "-keystore", file.path, "-storepass", "testtest"
        ).inheritIO().start().waitFor()
        assertEquals(0, code)
        val store = KeyStore.getInstance("PKCS12").apply { file.inputStream().use { load(it, "testtest".toCharArray()) } }
        return Device(store.getKey("k", "testtest".toCharArray()) as PrivateKey, store.getCertificate("k") as X509Certificate)
    }

    private fun tls(me: Device, allowed: Device?, revoked: Set<String> = emptySet()) = PeerTls(me.key, me.certificate) {
        PeerIdentity.authorizedId(it, allowed?.let { a -> mapOf(a.id to a.fingerprint) } ?: emptyMap(), revoked) != null
    }

    /** Renvoie ce que chaque côté a réussi à lire de l'autre (null = rien). */
    private fun exchange(serverTls: PeerTls, client: (Socket) -> Pair<java.io.InputStream, java.io.OutputStream>): Pair<Int?, Int?> {
        val listener = ServerSocket(0, 1, InetAddress.getLoopbackAddress())
        val pool = Executors.newSingleThreadExecutor()
        val server = pool.submit<Int?> {
            runCatching {
                val (ssl, _) = serverTls.secure(listener.accept(), asServer = true, timeoutMs = 3000)
                ssl.outputStream.write(1)
                ssl.outputStream.flush()
                ssl.inputStream.read().takeIf { it >= 0 }
            }.getOrNull()
        }
        val fromServer = runCatching {
            Socket(InetAddress.getLoopbackAddress(), listener.localPort).use { raw ->
                raw.soTimeout = 3000
                val (input, output) = client(raw)
                output.write(2)
                output.flush()
                input.read().takeIf { it >= 0 }
            }
        }.getOrNull()
        val fromClient = server.get(10, TimeUnit.SECONDS)
        listener.close()
        pool.shutdown()
        return fromClient to fromServer
    }

    private fun viaPeerTls(t: PeerTls): (Socket) -> Pair<java.io.InputStream, java.io.OutputStream> = { raw ->
        val (ssl, _) = t.secure(raw, asServer = false, timeoutMs = 3000)
        ssl.inputStream to ssl.outputStream
    }

    @Test fun sameFingerprintAndIdAsTheMac() {
        // Vecteur partagé avec SecurityTests.swift : clé publique factice 0x00..0x3F
        val fp = PeerIdentity.fingerprint(ByteArray(64) { it.toByte() })
        assertEquals("fdeab9acf3710362bd2658cdc9a29e8f9c757fcf9811603a8c447cd1d9151108", fp)
        assertTrue(PeerIdentity.isValidDeviceId(PeerIdentity.deviceId(fp)))
    }

    @Test fun pairedDevicesExchange() {
        val mac = device("mac"); val tablet = device("tablet")
        assertEquals(2 to 1, exchange(tls(tablet, mac), viaPeerTls(tls(mac, tablet))))
    }

    @Test fun unknownClientGetsNothing() {
        val mac = device("mac"); val tablet = device("tablet"); val intruder = device("intruder")
        val (server, client) = exchange(tls(tablet, mac), viaPeerTls(tls(intruder, tablet)))
        assertNull(server); assertNull(client)
    }

    @Test fun revokedClientGetsNothing() {
        val mac = device("mac"); val tablet = device("tablet")
        for (entry in listOf(mac.id, mac.fingerprint)) {
            val (server, client) = exchange(tls(tablet, mac, setOf(entry)), viaPeerTls(tls(mac, tablet)))
            assertNull(server); assertNull(client)
        }
    }

    @Test fun impostorServerIsRefused() {
        val mac = device("mac"); val tablet = device("tablet"); val impostor = device("impostor")
        val (server, client) = exchange(tls(impostor, mac), viaPeerTls(tls(mac, tablet)))
        assertNull(server); assertNull(client)
    }

    @Test fun plainTextTls12AndMissingCertificateAreRefused() {
        val mac = device("mac"); val tablet = device("tablet")
        val server = tls(tablet, mac)
        assertNull(exchange(server) { it.getInputStream() to it.getOutputStream() }.first)
        for (protocol in listOf("TLSv1.2", "TLSv1.3")) {
            val trustAll = object : javax.net.ssl.X509TrustManager {
                override fun checkClientTrusted(c: Array<out X509Certificate>?, a: String?) {}
                override fun checkServerTrusted(c: Array<out X509Certificate>?, a: String?) {}
                override fun getAcceptedIssuers() = emptyArray<X509Certificate>()
            }
            val context = SSLContext.getInstance(protocol).apply { init(null, arrayOf(trustAll), null) }
            val result = exchange(server) { raw ->
                val ssl = context.socketFactory.createSocket(raw, "localhost", raw.port, true) as javax.net.ssl.SSLSocket
                ssl.enabledProtocols = arrayOf(protocol)
                ssl.startHandshake()
                ssl.inputStream to ssl.outputStream
            }
            assertNull(result.first); assertNull(result.second)
        }
    }

    @Test fun pinPrefixNeeds128Bits() {
        val mac = device("mac")
        fun ok(pin: String) = PeerIdentity.authorizedId(mac.fingerprint, mapOf(mac.id to pin), emptySet()) != null
        assertTrue(ok("")); assertTrue(ok(mac.fingerprint.take(32)))
        assertFalse(ok(mac.fingerprint.take(8))); assertFalse(ok("0".repeat(64)))
    }

    @Test fun pathsCannotLeaveTheSharedFolder() {
        val root = tmp.newFolder("partage"); val outside = tmp.newFolder("dehors")
        File(outside, "secret.txt").writeText("secret")
        File(root, "ok").mkdirs()
        Files.createSymbolicLink(File(root, "lien").toPath(), outside.toPath())
        Files.createSymbolicLink(File(root, "pendant").toPath(), File(tmp.root, "absent").toPath())
        for (bad in listOf("../dehors/secret.txt", "/etc/hosts", "ok/../../x", "lien/secret.txt", "lien", "pendant/x", ".msynch-versions/a", "a\u0000b", "")) {
            assertFalse(bad, FolderIndexer.isContained(root, bad))
            assertNull(bad, FolderIndexer.readBlock(root, bad, 0))
            assertTrue(bad, runCatching { FolderIndexer.writeAtomically(root, bad, byteArrayOf(1), 1L) }.isFailure)
        }
        assertFalse(File(outside, "x").exists())
        assertTrue(FolderIndexer.isContained(root, "ok/nouveau/fichier.txt"))
        assertEquals(listOf("ok"), FolderIndexer.scanFolder(root).map { it.relativePath })
    }

    @Test fun missingRootIsNeverRecreated() {
        val gone = File(tmp.root, "absent")
        assertFalse(FolderIndexer.ensureDirectory(gone, "sous"))
        assertTrue(runCatching { FolderIndexer.writeAtomically(gone, "x.txt", byteArrayOf(), 1L) }.isFailure)
        assertFalse(gone.exists())
    }
}
