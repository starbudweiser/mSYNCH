package fr.stephan.msynch.core

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Environment
import android.util.Base64
import kotlinx.coroutines.*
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
    val paused: Boolean = false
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
    val online: Boolean = false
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
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var serverSocket: ServerSocket? = null
    private val outputs = ConcurrentHashMap<String, DataOutputStream>()
    private val connectingHosts = ConcurrentHashMap.newKeySet<String>()
    private val incomingBuffers = ConcurrentHashMap<String, MutableMap<Int, ByteArray>>()
    private val expectedEntries = ConcurrentHashMap<String, FileIndexEntry>()
    private val localIndexes = ConcurrentHashMap<String, List<FileIndexEntry>>()
    private val pendingRemoteIndexes = ConcurrentHashMap<String, Pair<String, JSONObject>>()

    private val _folders = MutableStateFlow<List<AndroidSyncFolder>>(loadSavedFolders())
    val folders = _folders.asStateFlow()

    private val _remoteOffers = MutableStateFlow<List<RemoteFolderOffer>>(emptyList())
    val remoteOffers = _remoteOffers.asStateFlow()

    private val _peers = MutableStateFlow<List<AndroidPeer>>(loadSavedPeers())
    val peers = _peers.asStateFlow()

    private val _events = MutableStateFlow<List<AndroidTransferEvent>>(emptyList())
    val events = _events.asStateFlow()

    private var nsdManager: NsdManager? = null
    private var registrationListener: NsdManager.RegistrationListener? = null
    private var discoveryListener: NsdManager.DiscoveryListener? = null

    fun start() {
        startServer()
        registerAndDiscoverNsd()
        startReconnectLoop()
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
                    launch { handleSocket(sock) }
                }
            }
        }
    }

    private fun startReconnectLoop() {
        scope.launch {
            while (isActive) {
                _peers.value.forEach { p ->
                    if (!p.online && p.host.isNotBlank()) {
                        connectToPeer(p.host, p.port)
                    }
                }
                delay(5000)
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
                                if (host.isNotBlank() && svcPort > 0) {
                                    connectToPeer(host, svcPort)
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
        val host = uri.host ?: ""
        val current = _peers.value.toMutableList()
        val idx = current.indexOfFirst { it.id == uri.deviceId }
        val peer = AndroidPeer(uri.deviceId, uri.name, host, uri.port, online = false)
        if (idx >= 0) current[idx] = peer else current.add(peer)
        _peers.value = current
        savePeers(current)
        if (host.isNotBlank()) connectToPeer(host, uri.port)
    }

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

        // Notify peers of our updated folder list and process any cached index immediately
        broadcastHelloToAll()
        scanAllFolders()
        pendingRemoteIndexes.remove(offer.id)?.let { (peerId, indexJson) ->
            scope.launch { handleRemoteIndex(peerId, indexJson) }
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

    fun scanAllFolders() {
        scope.launch {
            val updated = _folders.value.map { f ->
                if (f.paused) f
                else {
                    val entries = FolderIndexer.scanFolder(File(f.localPath))
                    val total = entries.sumOf { it.size }
                    localIndexes[f.id] = entries
                    broadcastIndex(f.id, entries)
                    f.copy(fileCount = entries.size, totalBytes = total, progress = 1f, activeFile = null)
                }
            }
            _folders.value = updated
        }
    }

    fun connectToPeer(host: String, port: Int) {
        val key = "$host:$port"
        if (!connectingHosts.add(key)) return
        scope.launch {
            try {
                val sock = Socket()
                sock.connect(InetSocketAddress(host, port), 4500)
                handleSocket(sock)
            } catch (_: Exception) {
            } finally {
                connectingHosts.remove(key)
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

    private suspend fun handleSocket(sock: Socket) {
        var remoteId: String? = null
        try {
            val input = DataInputStream(sock.getInputStream())
            val output = DataOutputStream(sock.getOutputStream())

            WireProtocol.writeFrame(output, WireType.HELLO, buildHelloJson())

            while (!sock.isClosed) {
                val frame = WireProtocol.readFrame(input) ?: break
                val (type, payload) = frame
                when (type) {
                    WireType.HELLO -> {
                        val o = JSONObject(payload)
                        val id = o.getString("deviceId")
                        val name = o.optString("deviceName", id)
                        remoteId = id
                        outputs[id] = output
                        markPeerOnline(id, name, sock.inetAddress.hostAddress ?: "", true)
                        parseRemoteOffers(id, name, o)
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
                    WireType.PING -> WireProtocol.writeFrame(output, WireType.PONG, null)
                    WireType.PONG -> {}
                }
            }
        } catch (_: Exception) {
        } finally {
            remoteId?.let { id ->
                outputs.remove(id)
                markPeerOnline(id, id, "", false)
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
        val arr = JSONArray()
        entries.forEach { arr.put(it.toJson()) }
        val msg = JSONObject().apply {
            put("folderId", folderId)
            put("entries", arr)
        }
        outputs.values.forEach { out ->
            runCatching { WireProtocol.writeFrame(out, WireType.INDEX, msg) }
        }
    }

    private fun handleRemoteIndex(peerId: String, json: JSONObject) {
        val folderId = json.getString("folderId")
        val folder = _folders.value.firstOrNull { it.id == folderId }
        if (folder == null) {
            // Cache index so accepting the remote offer starts syncing immediately!
            pendingRemoteIndexes[folderId] = peerId to json
            return
        }
        if (folder.paused) return

        val arr = json.optJSONArray("entries") ?: return
        val localMap = (localIndexes[folderId] ?: emptyList()).associateBy { it.relativePath }
        val out = outputs[peerId] ?: return

        for (i in 0 until arr.length()) {
            val entry = FileIndexEntry.fromJson(arr.getJSONObject(i))
            if (entry.deleted) continue
            if (localMap[entry.relativePath]?.sha256 == entry.sha256) continue

            val key = "$folderId|${entry.relativePath}"
            expectedEntries[key] = entry
            incomingBuffers[key] = ConcurrentHashMap()

            if (entry.blockHashes.isEmpty()) {
                FolderIndexer.writeAtomically(File(folder.localPath), entry.relativePath, ByteArray(0), entry.mtimeMs)
            } else {
                for (bIdx in entry.blockHashes.indices) {
                    val req = JSONObject().apply {
                        put("folderId", folderId)
                        put("relativePath", entry.relativePath)
                        put("blockIndex", bIdx)
                    }
                    runCatching { WireProtocol.writeFrame(out, WireType.REQ_BLOCK, req) }
                }
            }
        }
    }

    private fun handleBlockRequest(peerId: String, json: JSONObject) {
        val folderId = json.getString("folderId")
        val relPath = json.getString("relativePath")
        val bIdx = json.getInt("blockIndex")
        val folder = _folders.value.firstOrNull { it.id == folderId && !it.paused } ?: return
        val out = outputs[peerId] ?: return

        val bytes = FolderIndexer.readBlock(File(folder.localPath), relPath, bIdx) ?: return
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

    private fun handleBlockData(peerId: String, json: JSONObject) {
        val folderId = json.getString("folderId")
        val relPath = json.getString("relativePath")
        val bIdx = json.getInt("blockIndex")
        val sha = json.getString("sha256")
        val data = Base64.decode(json.getString("dataBase64"), Base64.DEFAULT)

        val check = MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }
        if (check != sha) return

        val key = "$folderId|$relPath"
        val entry = expectedEntries[key] ?: return
        val buf = incomingBuffers[key] ?: return
        buf[bIdx] = data

        val prog = buf.size.toFloat() / maxOf(1, entry.blockHashes.size).toFloat()
        _folders.value = _folders.value.map {
            if (it.id == folderId) it.copy(progress = prog, activeFile = File(relPath).name) else it
        }

        if (buf.size == entry.blockHashes.size) {
            val totalSize = entry.blockHashes.indices.sumOf { buf[it]?.size ?: 0 }
            val full = ByteArray(totalSize)
            var pos = 0
            for (i in entry.blockHashes.indices) {
                val part = buf[i] ?: continue
                System.arraycopy(part, 0, full, pos, part.size)
                pos += part.size
            }
            val folder = _folders.value.firstOrNull { it.id == folderId } ?: return
            FolderIndexer.writeAtomically(File(folder.localPath), relPath, full, entry.mtimeMs)
            incomingBuffers.remove(key)
            expectedEntries.remove(key)
            val entries = FolderIndexer.scanFolder(File(folder.localPath))
            localIndexes[folderId] = entries
            _folders.value = _folders.value.map {
                if (it.id == folderId) it.copy(
                    fileCount = entries.size,
                    totalBytes = entries.sumOf { e -> e.size },
                    progress = 1f,
                    activeFile = null
                ) else it
            }
            val peerName = _peers.value.firstOrNull { it.id == peerId }?.name ?: peerId
            val timeStr = java.text.SimpleDateFormat("HH:mm:ss", java.util.Locale.getDefault()).format(java.util.Date())
            _events.value = listOf(
                AndroidTransferEvent(timeStr, File(relPath).name, folder.name, peerName, full.size.toLong(), true)
            ) + _events.value.take(50)
        }
    }

    private fun markPeerOnline(id: String, name: String, host: String, online: Boolean) {
        val current = _peers.value.toMutableList()
        val idx = current.indexOfFirst { it.id == id }
        if (idx >= 0) {
            current[idx] = current[idx].copy(
                name = name.ifBlank { current[idx].name },
                online = online,
                host = host.ifBlank { current[idx].host }
            )
        } else if (online) {
            current.add(AndroidPeer(id, name, host, port, true))
        }
        _peers.value = current
        savePeers(current)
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
            AndroidPeer(o.getString("id"), o.getString("name"), o.optString("host", ""), o.optInt("port", 22840))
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
            })
        }
        context.getSharedPreferences("msynch_state", Context.MODE_PRIVATE)
            .edit().putString("peers", arr.toString()).apply()
    }
}
