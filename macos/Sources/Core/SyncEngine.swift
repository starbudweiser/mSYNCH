import AppKit
import CryptoKit
import Foundation

@MainActor
final class SyncEngine: ObservableObject {
    @Published var settings: AppSettings
    @Published var folders: [SyncFolder]
    @Published var peers: [PeerDevice]
    @Published var discoveredPeers: [DiscoveredPeer] = []
    @Published var conflicts: [ConflictItem]
    @Published var events: [TransferEvent]

    @Published var selectedNav: NavSection = .folders
    @Published var selectedFolderId: String? = nil
    @Published var folderFilter: FolderFilter = .all
    @Published var searchQuery: String = ""

    @Published var downloadRate: Double = 0
    @Published var uploadRate: Double = 0
    @Published var isAllPaused: Bool = false

    let store: Store
    let identity: DeviceIdentity
    private var transport: P2PTransport?
    private let trust = PeerTrust()
    private(set) var revoked: [String] = []
    private var expectedSources: [String: String] = [:] // key: folderId|path -> appareil attendu
    private var localIndexes: [String: [FileIndexEntry]] = [:]
    private var scanningFolders: Set<String> = []
    private var incomingBuffers: [String: [Int: Data]] = [:] // key: folderId|path
    private var expectedEntries: [String: FileIndexEntry] = [:]

    private var rateTimer: Timer?
    private var scanTimer: Timer?
    private var bytesInWindow: Int64 = 0
    private var bytesOutWindow: Int64 = 0
    private let isDemoMode: Bool

    init(demoMode: Bool = CommandLine.arguments.contains("--demo"), store: Store = Store()) {
        self.isDemoMode = demoMode
        self.store = store
        self.identity = DeviceIdentity(storageURL: store.identityURL)

        let loaded = store.load()
        self.settings = loaded.settings
        // Réinitialise tout état transitoire (.scanning / .syncing) figé lors d'une fermeture précédente
        self.folders = loaded.folders.map { f in
            var copy = f
            if !copy.paused && (copy.state == .scanning || copy.state == .syncing) {
                copy.state = .upToDate
                copy.progress = 1.0
                copy.activeFileName = nil
            }
            return copy
        }
        self.peers = loaded.peers.map { p in
            var copy = p
            copy.isOnline = false
            return copy
        }
        self.conflicts = loaded.conflicts
        self.events = loaded.events
        self.revoked = loaded.revoked ?? []
        trust.update(peers: peers, revoked: revoked)
        self.isAllPaused = !loaded.folders.isEmpty && loaded.folders.allSatisfy(\.paused)
        self.localIndexes = store.loadIndexes()

        L10n.currentLanguage = settings.language

        if demoMode {
            populateDemoData()
        } else {
            selectedFolderId = folders.first?.id
            setupTransport()
            startTimers()
            scanAllFolders()
        }
    }

    private func populateDemoData() {
        let fr = L10n.currentLanguage.resolvedCode == "fr"
        settings.deviceName = "Mac Studio"
        peers = [
            PeerDevice(
                id: "MSYN-9X2A-4T1K-8P5M",
                name: "Huion X50",
                platform: "Android",
                fingerprint: "a4f8c92e1b30",
                staticHost: "192.168.1.42",
                port: 22840,
                isOnline: true,
                currentHost: "Android · LAN",
                syncProgress: 0.74,
                lastSeen: Date()
            ),
            PeerDevice(
                id: "MSYN-2B7C-6M1D-5R9K",
                name: "MacBook Pro",
                platform: "macOS",
                fingerprint: "c81e4b90a12d",
                staticHost: "192.168.1.18",
                port: 22840,
                isOnline: true,
                currentHost: "macOS · LAN",
                syncProgress: 1.0,
                lastSeen: Date()
            ),
            PeerDevice(
                id: "MSYN-7P3N-8W4Q-1L6V",
                name: fr ? "Tablette de secours" : "Spare tablet",
                platform: "Android",
                fingerprint: "e52d7f109b44",
                staticHost: "192.168.1.10",
                port: 22840,
                isOnline: false,
                currentHost: nil,
                syncProgress: 1.0,
                lastSeen: Date().addingTimeInterval(-1080)
            )
        ]

        folders = [
            SyncFolder(
                id: "f-krita",
                name: fr ? "Croquis Krita" : "Krita sketches",
                localPath: "~/Demo/Krita",
                mode: .bidirectional,
                peerIds: ["MSYN-9X2A-4T1K-8P5M"],
                ignorePatterns: IgnoreRules.defaultPatterns,
                keepVersions: true,
                paused: false,
                state: .syncing,
                fileCount: 148,
                totalBytes: 2_576_980_377,
                progress: 0.74,
                activeFileName: fr ? "planche_04_encrage.kra" : "page_04_inks.kra",
                lastVerified: Date()
            ),
            SyncFolder(
                id: "f-ref",
                name: fr ? "Références" : "References",
                localPath: "~/Demo/References",
                mode: .sendOnly,
                peerIds: ["MSYN-9X2A-4T1K-8P5M", "MSYN-2B7C-6M1D-5R9K"],
                ignorePatterns: IgnoreRules.defaultPatterns,
                keepVersions: true,
                paused: false,
                state: .upToDate,
                fileCount: 1204,
                totalBytes: 9_341_553_868,
                progress: 1.0,
                activeFileName: nil,
                lastVerified: Date().addingTimeInterval(-120)
            ),
            SyncFolder(
                id: "f-notes",
                name: fr ? "Notes et scénarios" : "Notes and scripts",
                localPath: "~/Demo/Notes",
                mode: .bidirectional,
                peerIds: ["MSYN-9X2A-4T1K-8P5M", "MSYN-2B7C-6M1D-5R9K", "MSYN-7P3N-8W4Q-1L6V"],
                ignorePatterns: IgnoreRules.defaultPatterns,
                keepVersions: true,
                paused: false,
                state: .upToDate,
                fileCount: 86,
                totalBytes: 14_680_064,
                progress: 1.0,
                activeFileName: nil,
                lastVerified: Date().addingTimeInterval(-360)
            ),
            SyncFolder(
                id: "f-exports",
                name: fr ? "Exports tablette" : "Tablet exports",
                localPath: "~/Demo/Exports",
                mode: .receiveOnly,
                peerIds: ["MSYN-9X2A-4T1K-8P5M"],
                ignorePatterns: IgnoreRules.defaultPatterns,
                keepVersions: true,
                paused: true,
                state: .paused,
                fileCount: 312,
                totalBytes: 1_181_116_006,
                progress: 1.0,
                activeFileName: nil,
                lastVerified: Date().addingTimeInterval(-900)
            )
        ]

        events = [
            TransferEvent(
                id: "ev-1",
                timestamp: Date(),
                folderName: fr ? "Croquis Krita" : "Krita sketches",
                fileName: fr ? "planche_03_couleur.psd" : "page_03_colour.psd",
                peerName: "Huion X50",
                bytes: 50_960_793,
                isInbound: true
            ),
            TransferEvent(
                id: "ev-2",
                timestamp: Date().addingTimeInterval(-145),
                folderName: fr ? "Références" : "References",
                fileName: "palette_desert_v2.png",
                peerName: "Huion X50",
                bytes: 6_710_886,
                isInbound: true
            )
        ]

        conflicts = [
            ConflictItem(
                id: "c-1", folderId: "f-krita", folderName: fr ? "Croquis Krita" : "Krita sketches",
                relativePath: fr ? "planche_02.kra" : "page_02.kra", localPath: "", remotePath: "",
                localSize: 4_200_000, remoteSize: 4_350_000, localDate: Date(), remoteDate: Date(), remoteDeviceName: "Huion X50"
            )
        ]

        downloadRate = 14.2 * 1024 * 1024
        uploadRate = 3.8 * 1024 * 1024
        selectedFolderId = folders.first?.id
    }

    private func setupTransport() {
        transport?.stop()
        let t = P2PTransport(
            identity: identity,
            trust: trust,
            deviceName: settings.deviceName,
            port: settings.port,
            sharedFoldersProvider: { [weak self] peerId in
                guard let self else { return [] }
                // Lu depuis la file réseau : copie prise sur le fil principal.
                let folders = DispatchQueue.main.sync { MainActor.assumeIsolated { self.folders } }
                return folders.filter { Self.isShared($0, with: peerId) }.map { f in
                    WireSharedFolder(
                        id: f.id,
                        name: f.name,
                        mode: f.mode.rawValue,
                        fileCount: f.fileCount,
                        totalBytes: f.totalBytes
                    )
                }
            }
        )
        t.delegate = self
        t.start(enableBonjour: settings.enableBonjour)
        self.transport = t

        for peer in peers {
            if let host = peer.staticHost, !host.isEmpty {
                t.connect(host: host, port: peer.port, expectedId: peer.id)
            }
        }
    }

    private func startTimers() {
        rateTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.downloadRate = Double(self.bytesInWindow)
                self.uploadRate = Double(self.bytesOutWindow)
                self.bytesInWindow = 0
                self.bytesOutWindow = 0
            }
        }

        scanTimer = Timer.scheduledTimer(withTimeInterval: 45.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.scanAllFolders()
            }
        }
    }

    func persist() {
        guard !isDemoMode else { return }
        L10n.currentLanguage = settings.language
        store.save(PersistedState(
            settings: settings,
            folders: folders,
            peers: peers,
            conflicts: conflicts,
            events: Array(events.prefix(200)),
            revoked: revoked
        ))
    }

    /// Un dossier sans liste d'appareils est partagé avec tous les appareils autorisés.
    nonisolated static func isShared(_ folder: SyncFolder, with peerId: String) -> Bool {
        folder.peerIds.isEmpty || folder.peerIds.contains(peerId)
    }

    // MARK: - Appairage

    func beginPairing() -> String {
        trust.openPairing()
    }

    func endPairing() {
        trust.closePairing()
    }

    /// Racine absente (disque débranché, dossier déplacé) : le dossier est suspendu, rien n'est créé ni écrit.
    private func suspendIfRootMissing(_ index: Int) -> Bool {
        guard !FolderIndexer.rootExists(folders[index].localPath) else { return false }
        folders[index].state = .error
        folders[index].activeFileName = nil
        folders[index].errorMessage = folders[index].localPath
        return true
    }

    func applySettings(_ newSettings: AppSettings) {
        let networkChanged = newSettings.port != settings.port ||
            newSettings.enableBonjour != settings.enableBonjour ||
            newSettings.deviceName != settings.deviceName
        settings = newSettings
        L10n.currentLanguage = settings.language
        applyAppearance()
        persist()
        if networkChanged && !isDemoMode {
            setupTransport()
        }
    }

    func applyAppearance() {
        switch settings.appearance {
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .auto:
            NSApp.appearance = nil
        }
    }

    // MARK: - Folders

    func addFolder(_ folder: SyncFolder) {
        folders.append(folder)
        selectedFolderId = folder.id
        persist()
        transport?.broadcastHello()
        scanFolder(id: folder.id)
    }

    func updateFolder(_ folder: SyncFolder) {
        guard let idx = folders.firstIndex(where: { $0.id == folder.id }) else { return }
        folders[idx] = folder
        persist()
        transport?.broadcastHello()
        scanFolder(id: folder.id)
    }

    func removeFolder(id: String) {
        folders.removeAll { $0.id == id }
        localIndexes.removeValue(forKey: id)
        if selectedFolderId == id { selectedFolderId = folders.first?.id }
        persist()
        transport?.broadcastHello()
    }

    func togglePauseFolder(id: String) {
        guard let idx = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[idx].paused.toggle()
        folders[idx].state = folders[idx].paused ? .paused : .upToDate
        persist()
        if !folders[idx].paused {
            scanFolder(id: id)
        }
    }

    func togglePauseAll() {
        isAllPaused.toggle()
        for i in folders.indices {
            folders[i].paused = isAllPaused
            folders[i].state = isAllPaused ? .paused : .upToDate
        }
        persist()
        if !isAllPaused { scanAllFolders() }
    }

    func scanAllFolders() {
        guard !isDemoMode else { return }
        for f in folders where !f.paused {
            scanFolder(id: f.id)
        }
    }

    func scanFolder(id: String) {
        guard let idx = folders.firstIndex(where: { $0.id == id }) else { return }
        let folder = folders[idx]
        if folder.paused || scanningFolders.contains(id) { return }
        if suspendIfRootMissing(idx) { return }
        folders[idx].errorMessage = nil
        scanningFolders.insert(id)
        folders[idx].state = .scanning

        let path = folder.localPath
        let ignore = folder.ignorePatterns
        let previous = localIndexes[id] ?? []

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let entries = FolderIndexer.scanFolder(at: path, ignoreRaw: ignore, previous: previous)
            let fileEntries = entries.filter { !$0.isDir }
            let totalBytes = fileEntries.reduce(Int64(0)) { $0 + $1.size }
            Task { @MainActor in
                guard let self else { return }
                self.scanningFolders.remove(id)
                guard let i = self.folders.firstIndex(where: { $0.id == id }) else { return }
                if self.suspendIfRootMissing(i) { return }
                self.localIndexes[id] = entries
                self.folders[i].fileCount = fileEntries.count
                self.folders[i].totalBytes = totalBytes
                self.folders[i].lastVerified = Date()
                if self.folders[i].state == .scanning {
                    self.folders[i].state = .upToDate
                    self.folders[i].progress = 1.0
                }
                self.persist()
                let snapshot = self.localIndexes
                let storeRef = self.store
                DispatchQueue.global(qos: .background).async {
                    storeRef.saveIndexes(snapshot)
                }
                self.transport?.broadcastHello()
                self.broadcastIndex(folderId: id, entries: entries)
            }
        }
    }

    private func broadcastIndex(folderId: String, entries: [FileIndexEntry]) {
        guard let folder = folders.first(where: { $0.id == folderId }),
              folder.mode != .receiveOnly else { return }
        let targetPeerIds: [String]
        if folder.peerIds.isEmpty {
            targetPeerIds = peers.filter(\.isOnline).map(\.id)
        } else {
            targetPeerIds = folder.peerIds.filter { pid in
                peers.first(where: { $0.id == pid && $0.isOnline }) != nil
            }
        }
        guard !targetPeerIds.isEmpty else { return }

        // Découpe l'index par lots (<= 80 entrées ou <= 10 000 blocs par trame) pour ne jamais saturer la trame de 16 Mio
        var chunks: [[FileIndexEntry]] = []
        var current: [FileIndexEntry] = []
        var blockCount = 0
        for e in entries {
            if !current.isEmpty && (current.count >= 80 || blockCount + e.blockHashes.count > 10_000) {
                chunks.append(current)
                current = []
                blockCount = 0
            }
            current.append(e)
            blockCount += e.blockHashes.count
        }
        if !current.isEmpty || chunks.isEmpty {
            chunks.append(current)
        }

        for chunk in chunks {
            let msg = WireIndex(folderId: folderId, entries: chunk)
            for peerId in targetPeerIds {
                transport?.send(to: peerId, type: .index, payload: msg)
            }
        }
    }

    // MARK: - Peers

    func pairDevice(id: String, name: String, fingerprint: String, host: String?, port: Int, platform: String = "Android", token: String? = nil) {
        let cleanId = id.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let pin = fingerprint.count >= 32 ? fingerprint.lowercased() : ""
        // Un appareil dissocié ne revient jamais.
        guard PeerIdentity.isValidDeviceId(cleanId), cleanId != identity.deviceId,
              !revoked.contains(cleanId), pin.isEmpty || !revoked.contains(pin) else { return }
        enroll(id: cleanId, name: name.isEmpty ? cleanId : name, fingerprint: pin, host: host, port: port, platform: platform)
        if let h = host, !h.isEmpty {
            transport?.connect(host: h, port: port, expectedId: cleanId, token: token)
        }
    }

    private func enroll(id: String, name: String, fingerprint: String, host: String?, port: Int, platform: String) {
        // Les fiches d'avant TLS ne peuvent plus se connecter : le nouvel appairage reprend leurs dossiers.
        var legacy = peers.filter { $0.secured != true && $0.id != id && $0.platform == platform }
        if legacy.contains(where: { $0.name == name }) {
            legacy.removeAll { $0.name != name }
        } else if legacy.count != 1 {
            legacy = []
        }
        for old in legacy {
            for i in folders.indices where folders[i].peerIds.contains(old.id) {
                folders[i].peerIds = folders[i].peerIds.filter { $0 != old.id && $0 != id } + [id]
            }
            peers.removeAll { $0.id == old.id }
        }

        if let idx = peers.firstIndex(where: { $0.id == id }) {
            peers[idx].name = name
            if let host, !host.isEmpty { peers[idx].staticHost = host }
            peers[idx].port = port
            if !fingerprint.isEmpty { peers[idx].fingerprint = fingerprint }
            else if peers[idx].secured != true { peers[idx].fingerprint = "" }
            peers[idx].secured = true
        } else {
            peers.append(PeerDevice(
                id: id,
                name: name,
                platform: platform,
                fingerprint: fingerprint,
                staticHost: host,
                port: port,
                secured: true
            ))
        }
        trust.update(peers: peers, revoked: revoked)
        persist()
    }

    /// Dissociation définitive : l'identifiant et l'empreinte sont refusés à jamais.
    func removePeer(id: String) {
        if let peer = peers.first(where: { $0.id == id }) {
            revoked.append(peer.id)
            if peer.secured == true && peer.fingerprint.count >= 32 { revoked.append(peer.fingerprint) }
        }
        peers.removeAll { $0.id == id }
        for i in folders.indices where folders[i].peerIds.contains(id) {
            folders[i].peerIds.removeAll { $0 == id }
            // Une liste devenue vide voudrait dire « tous les appareils » : on suspend le partage.
            if folders[i].peerIds.isEmpty && !peers.isEmpty {
                folders[i].paused = true
                folders[i].state = .paused
            }
        }
        trust.update(peers: peers, revoked: revoked)
        transport?.disconnect(deviceId: id)
        persist()
    }

    // MARK: - Conflicts

    func resolveConflict(_ item: ConflictItem, keep: String) {
        let fm = FileManager.default
        if let i = folders.firstIndex(where: { $0.id == item.folderId }), suspendIfRootMissing(i) { return }
        if keep == "local" {
            try? fm.removeItem(atPath: item.remotePath)
        } else if keep == "remote" {
            if fm.fileExists(atPath: item.remotePath) {
                if let folder = folders.first(where: { $0.id == item.folderId }) {
                    FolderIndexer.backupVersionIfNeeded(at: folder.localPath, relativePath: item.relativePath, keepVersions: folder.keepVersions)
                }
                try? fm.removeItem(atPath: item.localPath)
                try? fm.moveItem(atPath: item.remotePath, toPath: item.localPath)
            }
        }
        // La version locale gardée devient la plus récente, pour que l'appareil distant l'adopte à son tour
        if keep != "remote" {
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: item.localPath)
        }
        conflicts.removeAll { $0.id == item.id }
        persist()
        scanFolder(id: item.folderId)
    }

    // MARK: - Computed stats

    var onlinePeersCount: Int { peers.filter(\.isOnline).count }
    var totalFilesCount: Int { folders.reduce(0) { $0 + $1.fileCount } }
    var totalBytesCount: Int64 { folders.reduce(0) { $0 + $1.totalBytes } }
    var upToDateFoldersCount: Int { folders.filter { !$0.paused && $0.state == .upToDate }.count }
    var syncingFoldersCount: Int { folders.filter { !$0.paused && ($0.state == .syncing || $0.state == .scanning) }.count }
    var pausedFoldersCount: Int { folders.filter(\.paused).count }

    var filteredFolders: [SyncFolder] {
        folders.filter { f in
            let matchesFilter: Bool
            switch folderFilter {
            case .all: matchesFilter = true
            case .syncing: matchesFilter = !f.paused && (f.state == .syncing || f.state == .scanning)
            case .upToDate: matchesFilter = !f.paused && f.state == .upToDate
            case .paused: matchesFilter = f.paused
            }
            if !matchesFilter { return false }
            let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty { return true }
            let peerNames = f.peerIds.compactMap { pid in peers.first(where: { $0.id == pid })?.name }.joined(separator: " ")
            return f.name.localizedCaseInsensitiveContains(q)
                || f.localPath.localizedCaseInsensitiveContains(q)
                || peerNames.localizedCaseInsensitiveContains(q)
        }
    }

    func peerNamesSummary(for folder: SyncFolder) -> String {
        let names = folder.peerIds.compactMap { pid in peers.first(where: { $0.id == pid })?.name }
        return names.isEmpty ? "—" : names.joined(separator: ", ")
    }
}

extension SyncEngine: P2PTransportDelegate {
    nonisolated func transportDidDiscoverPeers(_ peers: [DiscoveredPeer]) {
        Task { @MainActor in
            self.discoveredPeers = peers
        }
    }

    nonisolated func transportDidConnectPeer(deviceId: String, fingerprint: String, hello: WireHello, host: String, pairedAs: WirePair?) {
        Task { @MainActor in
            guard !self.revoked.contains(deviceId) else { return }
            if let pairedAs {
                self.enroll(
                    id: deviceId,
                    name: pairedAs.deviceName.isEmpty ? deviceId : pairedAs.deviceName,
                    fingerprint: fingerprint,
                    host: nil,
                    port: self.settings.port,
                    platform: pairedAs.platform
                )
            }
            guard let idx = self.peers.firstIndex(where: { $0.id == deviceId }) else { return }
            // Premier contact après une saisie de l'identifiant : l'empreinte complète est épinglée.
            self.peers[idx].fingerprint = fingerprint
            self.peers[idx].secured = true
            self.peers[idx].isOnline = true
            self.peers[idx].currentHost = "\(hello.platform) · LAN"
            self.peers[idx].lastSeen = Date()
            self.trust.update(peers: self.peers, revoked: self.revoked)
            self.persist()
            // Push our folder list & indexes to newly connected peer
            self.transport?.broadcastHello()
            for f in self.folders where !f.paused {
                if let entries = self.localIndexes[f.id] {
                    self.broadcastIndex(folderId: f.id, entries: entries)
                } else {
                    self.scanFolder(id: f.id)
                }
            }
        }
    }

    nonisolated func transportDidDisconnectPeer(deviceId: String) {
        Task { @MainActor in
            if let idx = self.peers.firstIndex(where: { $0.id == deviceId }) {
                self.peers[idx].isOnline = false
                self.peers[idx].lastSeen = Date()
            }
        }
    }

    nonisolated func transportDidReceiveIndex(from deviceId: String, index: WireIndex) {
        Task { @MainActor in
            guard let fIdx = self.folders.firstIndex(where: { $0.id == index.folderId }),
                  !self.folders[fIdx].paused,
                  self.folders[fIdx].mode != .sendOnly,
                  Self.isShared(self.folders[fIdx], with: deviceId),
                  !self.suspendIfRootMissing(fIdx) else {
                return
            }
            let ignored = IgnoreRules(raw: self.folders[fIdx].ignorePatterns)
            let localMap = Dictionary(
                (self.localIndexes[index.folderId] ?? []).map { ($0.relativePath.precomposedStringWithCanonicalMapping, $0) },
                uniquingKeysWith: { _, latest in latest }
            )

            for remoteEntry in index.entries where !remoteEntry.deleted {
                guard FolderIndexer.isContained(rootPath: self.folders[fIdx].localPath, relativePath: remoteEntry.relativePath),
                      !ignored.shouldIgnore(relativePath: remoteEntry.relativePath) else { continue }
                let normRel = remoteEntry.relativePath.precomposedStringWithCanonicalMapping
                if remoteEntry.isDir {
                    FolderIndexer.ensureDirectory(at: self.folders[fIdx].localPath, relativePath: normRel)
                    continue
                }
                if let local = localMap[normRel], !local.isDir, local.sha256 == remoteEntry.sha256 {
                    continue
                }
                // Une version distante plus ancienne (ou un index périmé) n'écrase jamais le fichier local ;
                // un conflit déjà signalé pour cette version n'est pas recopié.
                guard FolderIndexer.isRemoteNewer(at: self.folders[fIdx].localPath, relativePath: normRel, remoteMtimeMs: remoteEntry.mtimeMs),
                      !self.conflicts.contains(where: {
                          $0.folderId == index.folderId && $0.relativePath.precomposedStringWithCanonicalMapping == normRel
                              && $0.remoteSize == remoteEntry.size
                              && abs($0.remoteDate.timeIntervalSince1970 * 1000 - Double(remoteEntry.mtimeMs)) < 2
                      }) else {
                    continue
                }
                let key = "\(index.folderId)|\(normRel)"
                self.expectedEntries[key] = remoteEntry
                self.expectedSources[key] = deviceId
                self.incomingBuffers[key] = [:]
                self.folders[fIdx].state = .syncing
                self.folders[fIdx].activeFileName = URL(fileURLWithPath: normRel).lastPathComponent

                if remoteEntry.blockHashes.isEmpty {
                    // Empty file
                    try? FolderIndexer.writeFileAtomically(
                        at: self.folders[fIdx].localPath,
                        relativePath: normRel,
                        data: Data(),
                        mtimeMs: remoteEntry.mtimeMs,
                        keepVersions: self.folders[fIdx].keepVersions
                    )
                    var updated = (self.localIndexes[index.folderId] ?? []).filter { $0.relativePath.precomposedStringWithCanonicalMapping != normRel }
                    updated.append(remoteEntry)
                    self.localIndexes[index.folderId] = updated
                    let files = updated.filter { !$0.isDir }
                    self.folders[fIdx].fileCount = files.count
                    self.folders[fIdx].totalBytes = files.reduce(Int64(0)) { $0 + $1.size }
                    self.folders[fIdx].state = .upToDate
                    self.folders[fIdx].progress = 1.0
                    self.folders[fIdx].activeFileName = nil
                } else {
                    for bIdx in 0..<remoteEntry.blockHashes.count {
                        let req = WireReqBlock(folderId: index.folderId, relativePath: remoteEntry.relativePath, blockIndex: bIdx)
                        self.transport?.send(to: deviceId, type: .reqBlock, payload: req)
                    }
                }
            }
        }
    }

    nonisolated func transportDidReceiveBlockRequest(from deviceId: String, req: WireReqBlock) {
        Task { @MainActor [weak self] in
            guard let self,
                  let folder = self.folders.first(where: { $0.id == req.folderId }),
                  !folder.paused,
                  folder.mode != .receiveOnly,
                  Self.isShared(folder, with: deviceId),
                  !IgnoreRules(raw: folder.ignorePatterns).shouldIgnore(relativePath: req.relativePath) else {
                return
            }
            let rootPath = folder.localPath
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let blockData = FolderIndexer.readBlock(at: rootPath, relativePath: req.relativePath, blockIndex: req.blockIndex) else {
                    return
                }
                let hash = SHA256.hash(data: blockData).map { String(format: "%02x", $0) }.joined()
                let msg = WireBlockData(
                    folderId: req.folderId,
                    relativePath: req.relativePath,
                    blockIndex: req.blockIndex,
                    sha256: hash,
                    dataBase64: blockData.base64EncodedString()
                )
                Task { @MainActor in
                    self?.transport?.send(to: deviceId, type: .blockData, payload: msg)
                }
            }
        }
    }

    nonisolated func transportDidReceiveBlockData(from deviceId: String, block: WireBlockData) {
        Task { @MainActor in
            let normRel = block.relativePath.precomposedStringWithCanonicalMapping
            let key = "\(block.folderId)|\(normRel)"
            guard let entry = self.expectedEntries[key],
                  self.expectedSources[key] == deviceId,
                  let fIdx = self.folders.firstIndex(where: { $0.id == block.folderId }),
                  Self.isShared(self.folders[fIdx], with: deviceId),
                  !self.suspendIfRootMissing(fIdx),
                  block.blockIndex >= 0, block.blockIndex < entry.blockHashes.count,
                  let rawData = Data(base64Encoded: block.dataBase64) else {
                return
            }
            let check = SHA256.hash(data: rawData).map { String(format: "%02x", $0) }.joined()
            guard check == block.sha256 else { return }

            var buf = self.incomingBuffers[key] ?? [:]
            buf[block.blockIndex] = rawData
            self.incomingBuffers[key] = buf

            let totalBlocks = max(1, entry.blockHashes.count)
            self.folders[fIdx].progress = Double(buf.count) / Double(totalBlocks)

            if buf.count == entry.blockHashes.count {
                var full = Data()
                for i in 0..<entry.blockHashes.count {
                    if let part = buf[i] { full.append(part) }
                }
                let folder = self.folders[fIdx]
                let peerName = self.peers.first(where: { $0.id == deviceId })?.name ?? deviceId
                let targetPath = URL(fileURLWithPath: folder.localPath).appendingPathComponent(block.relativePath).path

                // Le fichier local a pu changer pendant le transfert
                guard FolderIndexer.isRemoteNewer(at: folder.localPath, relativePath: block.relativePath, remoteMtimeMs: entry.mtimeMs) else {
                    self.incomingBuffers.removeValue(forKey: key)
                    self.expectedEntries.removeValue(forKey: key)
                    self.folders[fIdx].state = .upToDate
                    self.folders[fIdx].progress = 1.0
                    self.folders[fIdx].activeFileName = nil
                    return
                }
                var isConflict = false

                // Conflict check if local file exists and differs
                if FileManager.default.fileExists(atPath: targetPath),
                   let localEntry = (self.localIndexes[folder.id] ?? []).first(where: { $0.relativePath == block.relativePath }),
                   localEntry.sha256 != entry.sha256,
                   abs(localEntry.mtimeMs - entry.mtimeMs) < 60_000 {
                    let conflictRel = FolderIndexer.conflictFilePath(relativePath: block.relativePath, remoteDeviceName: peerName)
                    try? FolderIndexer.writeFileAtomically(
                        at: folder.localPath,
                        relativePath: conflictRel,
                        data: full,
                        mtimeMs: entry.mtimeMs,
                        keepVersions: false
                    )
                    let conflictFull = URL(fileURLWithPath: folder.localPath).appendingPathComponent(conflictRel).path
                    self.conflicts.insert(ConflictItem(
                        id: UUID().uuidString,
                        folderId: folder.id,
                        folderName: folder.name,
                        relativePath: block.relativePath,
                        localPath: targetPath,
                        remotePath: conflictFull,
                        localSize: localEntry.size,
                        remoteSize: entry.size,
                        localDate: Date(timeIntervalSince1970: TimeInterval(localEntry.mtimeMs) / 1000.0),
                        remoteDate: Date(timeIntervalSince1970: TimeInterval(entry.mtimeMs) / 1000.0),
                        remoteDeviceName: peerName
                    ), at: 0)
                    isConflict = true
                } else {
                    try? FolderIndexer.writeFileAtomically(
                        at: folder.localPath,
                        relativePath: block.relativePath,
                        data: full,
                        mtimeMs: entry.mtimeMs,
                        keepVersions: folder.keepVersions
                    )
                }

                self.incomingBuffers.removeValue(forKey: key)
                self.expectedEntries.removeValue(forKey: key)
                // En conflit, le fichier local reste en place : son entrée d'index aussi
                var updated = self.localIndexes[folder.id] ?? []
                if !isConflict {
                    updated.removeAll { $0.relativePath.precomposedStringWithCanonicalMapping == normRel }
                    updated.append(entry)
                }
                self.localIndexes[folder.id] = updated
                let fileEntries = updated.filter { !$0.isDir }
                self.folders[fIdx].fileCount = fileEntries.count
                self.folders[fIdx].totalBytes = fileEntries.reduce(Int64(0)) { $0 + $1.size }
                self.folders[fIdx].state = .upToDate
                self.folders[fIdx].progress = 1.0
                self.folders[fIdx].activeFileName = nil

                self.events.insert(TransferEvent(
                    id: UUID().uuidString,
                    timestamp: Date(),
                    folderName: folder.name,
                    fileName: URL(fileURLWithPath: normRel).lastPathComponent,
                    peerName: peerName,
                    bytes: Int64(full.count),
                    isInbound: true
                ), at: 0)
                self.persist()
                let snapshot = self.localIndexes
                let storeRef = self.store
                DispatchQueue.global(qos: .background).async {
                    storeRef.saveIndexes(snapshot)
                }
            }
        }
    }

    nonisolated func transportDidRecordBytes(inbound: Int64, outbound: Int64) {
        Task { @MainActor in
            self.bytesInWindow += inbound
            self.bytesOutWindow += outbound
        }
    }
}
