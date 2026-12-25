package fr.stephan.msynch.core

import android.content.Context
import android.media.MediaScannerConnection
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Environment
import android.util.Base64
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.json.JSONArray
import org.json.JSONObject
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap

data class AndroidSyncFolder(
    val id: String,
    val name: String,
    val localPath: String,
    val mode: String = "bidirectional",
    val fileCount: Int = 0,
    val totalBytes: Long = 0,
    val progress: Float = 1f,
    val activeFile: String? = null,
    val paused: Boolean = false,
    /** Racine introuvable : dossier suspendu, rien n'est créé ni écrit. */
    val missing: Boolean = false
)

data class RemoteFolderOffer(
    val id: String,
    val name: String,
    val mode: String,
    val fileCount: Int,
    val totalBytes: Long,
    val peerId: String,
    val peerName: String
)

data class AndroidPeer(
    val id: String,
    val name: String,
    val host: String,
    val port: Int,
    val online: Boolean = false,
    /** Empreinte épinglée ; vide = épinglage par l'identifiant saisi. */
    val fingerprint: String = "",
    /** Jeton du QR code, gardé jusqu'à la première réponse du Mac. */
    val token: String = ""
)

data class AndroidTransferEvent(
    val time: String,
    val fileName: String,
    val folderName: String,
    val peerName: String,
    val bytes: Long,
    val inbound: Boolean
)

class P2PClientServer(
    private val context: Context,
    val identity: DeviceIdentity,
    private val port: Int = 22840
) {
    private data class DownloadTask(
        val peerId: String,
        val folderId: String,
        val entry: FileIndexEntry
    )

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var serverSocket: ServerSocket? = null
    private val outputs = ConcurrentHashMap<String, DataOutputStream>()
    private val sockets = ConcurrentHashMap<String, Socket>()
    private val connectingHosts = ConcurrentHashMap.newKeySet<String>()
    private val localIndexes = ConcurrentHashMap<String, List<FileIndexEntry>>()
    private val pendingRemoteIndexes = ConcurrentHashMap<String, MutableList<Pair<String, JSONObject>>>()
    private val queuedKeys = ConcurrentHashMap.newKeySet<String>()
    private val blockWaiters = ConcurrentHashMap<String, CompletableDeferred<ByteArray>>()
    private val downloadQueue = Channel<DownloadTask>(Channel.UNLIMITED)

    private val _folders = MutableStateFlow<List<AndroidSyncFolder>>(loadSavedFolders())
    val folders = _folders.asStateFlow()

    private val _remoteOffers = MutableStateFlow<List<RemoteFolderOffer>>(emptyList())
    val remoteOffers = _remoteOffers.asStateFlow()

    private val _peers = MutableStateFlow<List<AndroidPeer>>(loadSavedPeers())
    val peers = _peers.asStateFlow()

    private val revoked: MutableSet<String> = ConcurrentHashMap.newKeySet<String>().apply {
        addAll(context.getSharedPreferences("msynch_state", Context.MODE_PRIVATE).getStringSet("revoked", emptySet()) ?: emptySet())
    }

    private val tls by lazy { PeerTls(identity.privateKey, identity.certificate) { authorizedId(it) != null } }

    private fun authorizedId(fingerprint: String): String? =
        PeerIdentity.authorizedId(fingerprint, _peers.value.associate { it.id to it.fingerprint }, revoked)

    private val _events = MutableStateFlow<List<AndroidTransferEvent>>(emptyList())
    val events = _events.asStateFlow()

    private val _lastError = MutableStateFlow<String?>(null)
    val lastError = _lastError.asStateFlow()

    fun clearError() {
        _lastError.value = null
    }

    private var nsdManager: NsdManager? = null
    private var registrationListener: NsdManager.RegistrationListener? = null
    private var discoveryListener: NsdManager.DiscoveryListener? = null

    fun start() {
        startServer()
        startDownloadWorker()
        registerAndDiscoverNsd()
        startReconnectLoop()
        startPeriodicScanLoop()
        scanAllFolders()
    }

    fun stop() {
        runCatching { serverSocket?.close() }
        runCatching { registrationListener?.let { nsdManager?.unregisterService(it) } }
        runCatching { discoveryListener?.let { nsdManager?.stopServiceDiscovery(it) } }
        scope.cancel()
    }

    private fun startServer() {
        scope.launch {
            runCatching {
                val ss = ServerSocket(port)
                serverSocket = ss
                while (isActive && !ss.isClosed) {
                    val sock = ss.accept()
                    launch { handleSocket(sock, expectedId = null) }
                }
            }
        }
    }

    private fun startReconnectLoop() {
        scope.launch {
            while (isActive) {
                _peers.value.forEach { p ->
                    if (!p.online && p.host.isNotBlank()) {
                        connectToPeer(p.host, p.port, p.id)
                    }
                }
                delay(5000)
            }
        }
    }

    private fun startPeriodicScanLoop() {
        scope.launch {
            while (isActive) {
                delay(45_000)
                if (_folders.value.isNotEmpty()) {
                    scanAllFolders(requestRemoteSync = false)
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun registerAndDiscoverNsd() {
        runCatching {
            val mgr = context.getSystemService(Context.NSD_SERVICE) as? NsdManager ?: return
            nsdManager = mgr

            val info = NsdServiceInfo().apply {
                serviceName = identity.defaultName
                serviceType = "_msynch._tcp."
                port = this@P2PClientServer.port
                setAttribute("id", identity.deviceId)
                setAttribute("platform", "Android")
            }
            val regListener = object : NsdManager.RegistrationListener {
                override fun onServiceRegistered(serviceInfo: NsdServiceInfo) {}
                override fun onRegistrationFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {}
                override fun onServiceUnregistered(serviceInfo: NsdServiceInfo) {}
                override fun onUnregistrationFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {}
            }
            registrationListener = regListener
            mgr.registerService(info, NsdManager.PROTOCOL_DNS_SD, regListener)

            val discListener = object : NsdManager.DiscoveryListener {
                override fun onDiscoveryStarted(regType: String) {}
                override fun onServiceFound(service: NsdServiceInfo) {
                    if (service.serviceName == identity.defaultName) return
                    runCatching {
                        mgr.resolveService(service, object : NsdManager.ResolveListener {
                            override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {}
                            override fun onServiceResolved(resolved: NsdServiceInfo) {
                                val host = resolved.host?.hostAddress ?: return
                                val svcPort = resolved.port
                                // Seuls les appareils déjà appairés sont contactés
                                val peerId = resolved.attributes["id"]?.toString(Charsets.UTF_8) ?: return
                                val peer = _peers.value.firstOrNull { it.id == peerId } ?: return
                                if (!peer.online && host.isNotBlank() && svcPort > 0) {
                                    connectToPeer(host, svcPort, peerId)
                                }
                            }
                        })
                    }
                }
                override fun onServiceLost(service: NsdServiceInfo) {}
                override fun onDiscoveryStopped(serviceType: String) {}
                override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {}
                override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}
            }
            discoveryListener = discListener
            mgr.discoverServices("_msynch._tcp.", NsdManager.PROTOCOL_DNS_SD, discListener)
        }
    }

    fun pairAndConnect(uri: PairingUri) {
        val id = uri.deviceId.trim().uppercase()
        val pin = if (uri.fingerprint.length >= 32) uri.fingerprint.lowercase() else ""
        val refusal = when {
            !PeerIdentity.isValidDeviceId(id) -> localized(
                "Identifiant du Mac requis (MSYN-…), ou scannez son QR code", "Mac ID required (MSYN-…), or scan its QR code",
                "Se necesita el ID del Mac (MSYN-…) o escanea su código QR", "Serve l'ID del Mac (MSYN-…) o scansiona il QR")
            id in revoked || pin in revoked -> localized(
                "Appareil dissocié : refusé définitivement", "Unpaired device: permanently refused",
                "Dispositivo desvinculado: rechazado definitivamente", "Dispositivo dissociato: rifiutato definitivamente")
            else -> null
        }
        if (refusal != null) {
            _lastError.value = refusal
            return
        }
        val current = _peers.value.toMutableList()
        val idx = current.indexOfFirst { it.id == id }
        val old = current.getOrNull(idx)
        val host = uri.host?.takeIf { it.isNotBlank() } ?: old?.host ?: ""
        val peer = AndroidPeer(
            id, uri.name, host, uri.port,
            online = old?.online ?: false,
            fingerprint = pin.ifEmpty { old?.fingerprint ?: "" },
            token = uri.token
        )
        if (idx >= 0) current[idx] = peer else current.add(peer)
        _peers.value = current
        savePeers(current)
        if (host.isNotBlank()) connectToPeer(host, uri.port, id)
    }

    /** Dissociation définitive, appelée après confirmation. */
    fun unpair(peerId: String) {
        val peer = _peers.value.firstOrNull { it.id == peerId }
        revoked.add(peerId)
        peer?.fingerprint?.takeIf { it.length >= 32 }?.let { revoked.add(it) }
        context.getSharedPreferences("msynch_state", Context.MODE_PRIVATE)
            .edit().putStringSet("revoked", revoked.toSet()).apply()
        _peers.value = _peers.value.filterNot { it.id == peerId }
        savePeers(_peers.value)
        _remoteOffers.value = _remoteOffers.value.filterNot { it.peerId == peerId }
        pendingRemoteIndexes.values.forEach { chunks -> synchronized(chunks) { chunks.removeAll { it.first == peerId } } }
        outputs.remove(peerId)
        // Fermer TLS écrit sur le réseau : interdit sur le fil de l'interface
        sockets.remove(peerId)?.let { socket -> scope.launch { runCatching { socket.close() } } }
    }

    private fun localized(fr: String, en: String, es: String, it: String): String =
        when (java.util.Locale.getDefault().language) { "fr" -> fr; "es" -> es; "it" -> it; else -> en }

    fun defaultPathForFolder(name: String): String {
        val safe = name.replace(Regex("[^A-Za-z0-9._ -]"), "_").trim().ifBlank { "Dossier" }
        val base = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS)
        return File(File(base, "mSYNCH"), safe).absolutePath
    }

    fun acceptRemoteOffer(offer: RemoteFolderOffer, customPath: String? = null) {
        val targetPath = customPath?.takeIf { it.isNotBlank() } ?: defaultPathForFolder(offer.name)
        val dir = File(targetPath)
        if (!dir.exists()) dir.mkdirs()

        val list = _folders.value.toMutableList()
        if (list.none { it.id == offer.id }) {
            list.add(
                AndroidSyncFolder(
                    id = offer.id,
                    name = offer.name,
                    localPath = targetPath,
                    mode = offer.mode,
                    fileCount = offer.fileCount,
                    totalBytes = offer.totalBytes
                )
            )
            _folders.value = list
            saveFolders(list)
        }
        _remoteOffers.value = _remoteOffers.value.filterNot { it.id == offer.id }

        // Notify peers of our updated folder list and process all cached index chunks immediately
        broadcastHelloToAll()
        scanAllFolders()
        pendingRemoteIndexes.remove(offer.id)?.let { chunks ->
            scope.launch {
                chunks.forEach { (peerId, indexJson) ->
                    handleRemoteIndex(peerId, indexJson)
                }
            }
        }
    }

    fun addFolder(id: String, name: String, path: String) {
        val cleanId = id.ifBlank { "msyn-" + System.currentTimeMillis().toString(36) }
        val dir = File(path)
        if (!dir.exists()) dir.mkdirs()
        val list = _folders.value.toMutableList()
        list.add(AndroidSyncFolder(cleanId, name, path))
        _folders.value = list
        saveFolders(list)
        broadcastHelloToAll()
        scanAllFolders()
    }

    fun removeFolder(folderId: String) {
        val list = _folders.value.filterNot { it.id == folderId }
        _folders.value = list
        saveFolders(list)
        broadcastHelloToAll()
    }

    fun togglePause(folderId: String) {
        val list = _folders.value.map {
            if (it.id == folderId) it.copy(paused = !it.paused) else it
        }
        _folders.value = list
        saveFolders(list)
    }

    fun scanAllFolders(requestRemoteSync: Boolean = false) {
        scope.launch {
            val updated = _folders.value.map { f ->
                if (f.paused) f
                else if (!File(f.localPath).isDirectory) f.copy(missing = true, progress = 1f, activeFile = null)
                else {
                    val entries = FolderIndexer.scanFolder(File(f.localPath), localIndexes[f.id] ?: emptyList())
                    val files = entries.filterNot { it.isDirectory }
                    val total = files.sumOf { it.size }
                    localIndexes[f.id] = entries
                    broadcastIndex(f.id, entries)
                    f.copy(fileCount = files.size, totalBytes = total, progress = 1f, activeFile = null, missing = false)
                }
            }
            _folders.value = updated
            if (requestRemoteSync) {
                broadcastHelloToAll()
            }
        }
    }

    fun connectToPeer(host: String, port: Int, peerId: String) {
        if (!connectingHosts.add(peerId)) return
        scope.launch {
            try {
                val sock = Socket()
                sock.connect(InetSocketAddress(host, port), 4500)
                handleSocket(sock, expectedId = peerId)
            } catch (_: Exception) {
            } finally {
                connectingHosts.remove(peerId)
            }
        }
    }

    private fun buildHelloJson(): JSONObject {
        val sharedArr = JSONArray()
        _folders.value.forEach { f ->
            sharedArr.put(JSONObject().apply {
                put("id", f.id)
                put("name", f.name)
                put("mode", f.mode)
                put("fileCount", f.fileCount)
                put("totalBytes", f.totalBytes)
            })
        }
        return JSONObject().apply {
            put("protocolVersion", WireProtocol.VERSION)
            put("deviceId", identity.deviceId)
            put("deviceName", identity.defaultName)
            put("platform", "Android")
            put("fingerprint", identity.fingerprint)
            put("sharedFolderIds", JSONArray(_folders.value.map { it.id }))
            put("sharedFolders", sharedArr)
        }
    }

    private fun broadcastHelloToAll() {
        scope.launch {
            val hello = buildHelloJson()
            outputs.values.forEach { out ->
                runCatching { WireProtocol.writeFrame(out, WireType.HELLO, hello) }
            }
        }
    }

    /** [expectedId] : appareil visé pour une connexion sortante, null pour une connexion entrante. */
    private suspend fun handleSocket(raw: Socket, expectedId: String?) {
        var remoteId: String? = null
        var output: DataOutputStream? = null
        var sock: Socket = raw
        try {
            // Rien n'est échangé tant que le certificat du pair n'est pas reconnu
            val (ssl, fingerprint) = tls.secure(raw, asServer = expectedId == null)
            sock = ssl
            val peerId = authorizedId(fingerprint) ?: return
            if (expectedId != null && peerId != expectedId) return

            val input = DataInputStream(ssl.inputStream)
            val out = DataOutputStream(ssl.outputStream)
            output = out

            val token = _peers.value.firstOrNull { it.id == peerId }?.token.orEmpty()
            if (expectedId != null && token.isNotEmpty()) {
                WireProtocol.writeFrame(out, WireType.PAIR, JSONObject().apply {
                    put("token", token)
                    put("deviceName", identity.defaultName)
                    put("platform", "Android")
                })
            }
            WireProtocol.writeFrame(out, WireType.HELLO, buildHelloJson())

            while (!ssl.isClosed) {
                val frame = WireProtocol.readFrame(input) ?: break
                val (type, payload) = frame
                if (authorizedId(fingerprint) != peerId) break
                when (type) {
                    WireType.HELLO -> {
                        val o = JSONObject(payload)
                        if (o.getString("deviceId") != peerId) break
                        val name = o.optString("deviceName", peerId)
                        if (remoteId == null) ssl.soTimeout = 0
                        remoteId = peerId
                        outputs[peerId] = out
                        sockets[peerId] = ssl
                        markPeerOnline(peerId, name, ssl.inetAddress.hostAddress ?: "", fingerprint)
                        parseRemoteOffers(peerId, name, o)
                        localIndexes.forEach { (fid, entries) -> broadcastIndex(fid, entries) }
                    }
                    WireType.INDEX -> {
                        val rid = remoteId ?: continue
                        handleRemoteIndex(rid, JSONObject(payload))
                    }
                    WireType.REQ_BLOCK -> {
                        val rid = remoteId ?: continue
                        handleBlockRequest(rid, JSONObject(payload))
                    }
                    WireType.BLOCK_DATA -> {
                        val rid = remoteId ?: continue
                        handleBlockData(rid, JSONObject(payload))
                    }
                    WireType.PING -> WireProtocol.writeFrame(out, WireType.PONG, null)
                    WireType.PONG, WireType.PAIR -> {}
                }
            }
        } catch (_: Exception) {
        } finally {
            val id = remoteId
            val out = output
            if (id != null && out != null && outputs.remove(id, out)) {
                sockets.remove(id, sock)
                markPeerOffline(id)
            }
            runCatching { sock.close() }
        }
    }

    private fun parseRemoteOffers(peerId: String, peerName: String, hello: JSONObject) {
        val localIds = _folders.value.map { it.id }.toSet()
        val offers = mutableListOf<RemoteFolderOffer>()

        val sharedFolders = hello.optJSONArray("sharedFolders")
        if (sharedFolders != null) {
            for (i in 0 until sharedFolders.length()) {
                val f = sharedFolders.getJSONObject(i)
                val fid = f.optString("id")
                if (fid.isBlank() || fid in localIds) continue
                offers.add(
                    RemoteFolderOffer(
                        id = fid,
                        name = f.optString("name", fid),
                        mode = f.optString("mode", "bidirectional"),
                        fileCount = f.optInt("fileCount", 0),
                        totalBytes = f.optLong("totalBytes", 0),
                        peerId = peerId,
                        peerName = peerName
                    )
                )
            }
        } else {
            val ids = hello.optJSONArray("sharedFolderIds") ?: JSONArray()
            for (i in 0 until ids.length()) {
                val fid = ids.optString(i)
                if (fid.isBlank() || fid in localIds) continue
                offers.add(
                    RemoteFolderOffer(
                        id = fid,
                        name = fid,
                        mode = "bidirectional",
                        fileCount = 0,
                        totalBytes = 0,
                        peerId = peerId,
                        peerName = peerName
                    )
                )
            }
        }

        val otherPeerOffers = _remoteOffers.value.filterNot { it.peerId == peerId }
        _remoteOffers.value = otherPeerOffers + offers
    }

    private fun broadcastIndex(folderId: String, entries: List<FileIndexEntry>) {
        val chunks = mutableListOf<List<FileIndexEntry>>()
        val current = mutableListOf<FileIndexEntry>()
        var blockCount = 0
        for (e in entries) {
            if (current.isNotEmpty() && (current.size >= 80 || blockCount + e.blockHashes.size > 10_000)) {
                chunks.add(current.toList())
                current.clear()
                blockCount = 0
            }
            current.add(e)
            blockCount += e.blockHashes.size
        }
        if (current.isNotEmpty() || chunks.isEmpty()) {
            chunks.add(current.toList())
        }

        for (chunk in chunks) {
            val arr = JSONArray()
            chunk.forEach { arr.put(it.toJson()) }
            val msg = JSONObject().apply {
                put("folderId", folderId)
                put("entries", arr)
            }
            outputs.values.forEach { out ->
                runCatching { WireProtocol.writeFrame(out, WireType.INDEX, msg) }
            }
        }
    }

    private fun startDownloadWorker() {
        scope.launch {
            for (task in downloadQueue) {
                val dedupKey = "${task.folderId}|${FolderIndexer.normalizeRel(task.entry.relativePath)}"
                try {
                    processDownloadTask(task)
                } catch (e: Exception) {
                    _lastError.value = e.message ?: (when (java.util.Locale.getDefault().language) { "fr" -> "Erreur d'écriture"; "es" -> "Error de escritura"; "it" -> "Errore di scrittura"; else -> "Write error" } + " (${task.entry.relativePath})")
                } finally {
                    queuedKeys.remove(dedupKey)
                }
            }
        }
    }

    private suspend fun processDownloadTask(task: DownloadTask) {
        val folder = _folders.value.firstOrNull { it.id == task.folderId } ?: return
        if (folder.paused) return
        val rootDir = File(folder.localPath)
        if (!rootDir.isDirectory) {
            suspendMissing(folder)
            return
        }

        val entry = task.entry
        val normRel = FolderIndexer.normalizeRel(entry.relativePath)
        if (!FolderIndexer.isAcceptedRemotePath(rootDir, normRel)) return
        val fileName = File(normRel).name

        if (entry.blockHashes.isEmpty()) {
            val written = FolderIndexer.writeAtomically(rootDir, normRel, ByteArray(0), entry.mtimeMs)
            onFileSynced(task.peerId, folder, written, entry.copy(relativePath = normRel))
            return
        }

        val totalBlocks = entry.blockHashes.size
        val window = 4
        var bIdx = 0

        // Nettoyer un éventuel ancien .tmp incomplet
        runCatching { FolderIndexer.tempFileFor(rootDir, normRel).delete() }

        while (bIdx < totalBlocks) {
            val currentOut = outputs[task.peerId] ?: return
            val batchEnd = minOf(bIdx + window, totalBlocks)
            val batchDeferreds = ArrayList<Pair<Int, CompletableDeferred<ByteArray>>>(batchEnd - bIdx)

            for (i in bIdx until batchEnd) {
                val waiterKey = "${task.folderId}|$normRel|$i"
                val deferred = CompletableDeferred<ByteArray>()
                blockWaiters[waiterKey] = deferred
                batchDeferreds.add(i to deferred)

                val req = JSONObject().apply {
                    put("folderId", task.folderId)
                    put("relativePath", entry.relativePath)
                    put("blockIndex", i)
                }
                val sent = runCatching { WireProtocol.writeFrame(currentOut, WireType.REQ_BLOCK, req) }.isSuccess
                if (!sent) {
                    batchDeferreds.forEach { (idx, _) -> blockWaiters.remove("${task.folderId}|$normRel|$idx") }
                    return
                }
            }

            for ((idx, deferred) in batchDeferreds) {
                val waiterKey = "${task.folderId}|$normRel|$idx"
                val blockBytes = withTimeoutOrNull(25_000L) { deferred.await() }
                blockWaiters.remove(waiterKey)
                if (blockBytes == null) {
                    return
                }
                FolderIndexer.writeBlockToTemp(rootDir, normRel, idx, blockBytes)
            }

            bIdx = batchEnd
            val prog = bIdx.toFloat() / totalBlocks.toFloat()
            _folders.value = _folders.value.map {
                if (it.id == task.folderId) it.copy(progress = prog, activeFile = fileName) else it
            }
        }

        // Le fichier a pu changer sur la tablette pendant le transfert
        val current = File(rootDir, normRel)
        if (current.isFile && entry.mtimeMs <= current.lastModified()) {
            _folders.value = _folders.value.map { if (it.id == task.folderId) it.copy(progress = 1f, activeFile = null) else it }
            return
        }
        val finalFile = FolderIndexer.finalizeTempFile(rootDir, normRel, entry.size, entry.mtimeMs)
        onFileSynced(task.peerId, folder, finalFile, entry.copy(relativePath = normRel))
    }

    private fun suspendMissing(folder: AndroidSyncFolder) {
        _folders.value = _folders.value.map {
            if (it.id == folder.id) it.copy(missing = true, progress = 1f, activeFile = null) else it
        }
        _lastError.value = localized(
            "Dossier suspendu, introuvable : ${folder.localPath}", "Folder suspended, not found: ${folder.localPath}",
            "Carpeta suspendida, no encontrada: ${folder.localPath}", "Cartella sospesa, non trovata: ${folder.localPath}")
    }

    private fun onFileSynced(peerId: String, folder: AndroidSyncFolder, writtenFile: File, entry: FileIndexEntry) {
        runCatching {
            MediaScannerConnection.scanFile(context, arrayOf(writtenFile.absolutePath), null, null)
        }
        val prev = localIndexes[folder.id] ?: emptyList()
        val normRel = FolderIndexer.normalizeRel(entry.relativePath)
        val updatedEntries = (prev.filterNot { FolderIndexer.normalizeRel(it.relativePath) == normRel } + entry).sortedBy { it.relativePath }
        val files = updatedEntries.filterNot { it.isDirectory }
        localIndexes[folder.id] = updatedEntries
        _folders.value = _folders.value.map {
            if (it.id == folder.id) it.copy(
                fileCount = files.size,
                totalBytes = files.sumOf { e -> e.size },
                progress = 1f,
                activeFile = null
            ) else it
        }
        val peerName = _peers.value.firstOrNull { it.id == peerId }?.name ?: peerId
        val timeStr = java.text.SimpleDateFormat("HH:mm:ss", java.util.Locale.getDefault()).format(java.util.Date())
        _events.value = listOf(
            AndroidTransferEvent(timeStr, writtenFile.name, folder.name, peerName, entry.size, true)
        ) + _events.value.take(50)
    }

    private fun handleRemoteIndex(peerId: String, json: JSONObject) {
        val folderId = json.getString("folderId")
        val folder = _folders.value.firstOrNull { it.id == folderId }
        if (folder == null) {
            val list = pendingRemoteIndexes.getOrPut(folderId) { java.util.Collections.synchronizedList(mutableListOf()) }
            list.add(peerId to json)
            return
        }
        if (folder.paused) return

        val rootDir = File(folder.localPath)
        if (!rootDir.isDirectory) {
            suspendMissing(folder)
            return
        }
        val arr = json.optJSONArray("entries") ?: return
        val localMap = (localIndexes[folderId] ?: emptyList()).associateBy { FolderIndexer.normalizeRel(it.relativePath) }

        for (i in 0 until arr.length()) {
            val entry = FileIndexEntry.fromJson(arr.getJSONObject(i))
            if (entry.deleted) continue
            val normRel = FolderIndexer.normalizeRel(entry.relativePath)
            if (!FolderIndexer.isAcceptedRemotePath(rootDir, normRel)) continue

            if (entry.isDirectory) {
                runCatching { FolderIndexer.ensureDirectory(rootDir, normRel) }
                continue
            }

            val local = localMap[normRel]
            if (local != null && !local.isDirectory && local.sha256 == entry.sha256) continue
            // Une version distante plus ancienne (ou un index périmé) n'écrase jamais le fichier de la tablette
            val target = File(rootDir, normRel)
            if (target.isFile && entry.mtimeMs <= target.lastModified()) continue

            val dedupKey = "$folderId|$normRel"
            if (queuedKeys.add(dedupKey)) {
                downloadQueue.trySend(DownloadTask(peerId, folderId, entry))
            }
        }
    }

    private fun handleBlockRequest(peerId: String, json: JSONObject) {
        val folderId = json.getString("folderId")
        val relPath = json.getString("relativePath")
        val bIdx = json.getInt("blockIndex")
        val folder = _folders.value.firstOrNull { it.id == folderId && !it.paused } ?: return
        val out = outputs[peerId] ?: return
        if (!FolderIndexer.isAcceptedRemotePath(File(folder.localPath), FolderIndexer.normalizeRel(relPath))) return

        scope.launch {
            val bytes = FolderIndexer.readBlock(File(folder.localPath), relPath, bIdx) ?: return@launch
            val hash = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
            val resp = JSONObject().apply {
                put("folderId", folderId)
                put("relativePath", relPath)
                put("blockIndex", bIdx)
                put("sha256", hash)
                put("dataBase64", Base64.encodeToString(bytes, Base64.NO_WRAP))
            }
            runCatching { WireProtocol.writeFrame(out, WireType.BLOCK_DATA, resp) }
        }
    }

    private fun handleBlockData(peerId: String, json: JSONObject) {
        val folderId = json.getString("folderId")
        val relPath = FolderIndexer.normalizeRel(json.getString("relativePath"))
        val bIdx = json.getInt("blockIndex")
        val sha = json.getString("sha256")
        val data = Base64.decode(json.getString("dataBase64"), Base64.DEFAULT)

        val check = MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }
        if (check != sha) return

        val waiterKey = "$folderId|$relPath|$bIdx"
        blockWaiters[waiterKey]?.complete(data)
    }

    /** Uniquement pour un pair déjà inscrit : une connexion n'ajoute jamais d'appareil. */
    private fun markPeerOnline(id: String, name: String, host: String, fingerprint: String) {
        _peers.value = _peers.value.map {
            if (it.id == id) it.copy(
                name = name.ifBlank { it.name },
                online = true,
                host = host.ifBlank { it.host },
                fingerprint = fingerprint,
                token = ""
            ) else it
        }
        savePeers(_peers.value)
    }

    private fun markPeerOffline(id: String) {
        _peers.value = _peers.value.map { if (it.id == id) it.copy(online = false) else it }
        savePeers(_peers.value)
    }

    private fun loadSavedFolders(): List<AndroidSyncFolder> {
        val raw = context.getSharedPreferences("msynch_state", Context.MODE_PRIVATE).getString("folders", null)
            ?: return emptyList()
        val arr = runCatching { JSONArray(raw) }.getOrNull() ?: return emptyList()
        return List(arr.length()) { i ->
            val o = arr.getJSONObject(i)
            AndroidSyncFolder(
                id = o.getString("id"),
                name = o.getString("name"),
                localPath = o.getString("localPath"),
                mode = o.optString("mode", "bidirectional"),
                paused = o.optBoolean("paused", false)
            )
        }
    }

    private fun saveFolders(list: List<AndroidSyncFolder>) {
        val arr = JSONArray()
        list.forEach {
            arr.put(JSONObject().apply {
                put("id", it.id)
                put("name", it.name)
                put("localPath", it.localPath)
                put("mode", it.mode)
                put("paused", it.paused)
            })
        }
        context.getSharedPreferences("msynch_state", Context.MODE_PRIVATE)
            .edit().putString("folders", arr.toString()).apply()
    }

    private fun loadSavedPeers(): List<AndroidPeer> {
        val raw = context.getSharedPreferences("msynch_state", Context.MODE_PRIVATE).getString("peers", null)
            ?: return emptyList()
        val arr = runCatching { JSONArray(raw) }.getOrNull() ?: return emptyList()
        return List(arr.length()) { i ->
            val o = arr.getJSONObject(i)
            AndroidPeer(
                o.getString("id"), o.getString("name"), o.optString("host", ""), o.optInt("port", 22840),
                fingerprint = o.optString("fingerprint", ""), token = o.optString("token", "")
            )
        }
    }

    private fun savePeers(list: List<AndroidPeer>) {
        val arr = JSONArray()
        list.forEach {
            arr.put(JSONObject().apply {
                put("id", it.id)
                put("name", it.name)
                put("host", it.host)
                put("port", it.port)
                put("fingerprint", it.fingerprint)
                put("token", it.token)
            })
        }
        context.getSharedPreferences("msynch_state", Context.MODE_PRIVATE)
            .edit().putString("peers", arr.toString()).apply()
    }
}
