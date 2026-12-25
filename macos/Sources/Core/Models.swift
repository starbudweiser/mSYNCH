import Foundation

enum SyncMode: String, Codable, CaseIterable, Identifiable {
    case bidirectional
    case sendOnly
    case receiveOnly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bidirectional: return L10n.t("folder.mode.bidirectional")
        case .sendOnly: return L10n.t("folder.mode.sendOnly")
        case .receiveOnly: return L10n.t("folder.mode.receiveOnly")
        }
    }
}

enum FolderSyncState: String, Codable {
    case upToDate
    case syncing
    case scanning
    case paused
    case error
}

struct FileIndexEntry: Codable, Equatable, Hashable {
    let relativePath: String
    let size: Int64
    let mtimeMs: Int64
    let deleted: Bool
    let sha256: String
    let blockHashes: [String]
    let isDirectory: Bool?

    init(
        relativePath: String,
        size: Int64,
        mtimeMs: Int64,
        deleted: Bool,
        sha256: String,
        blockHashes: [String],
        isDirectory: Bool? = nil
    ) {
        self.relativePath = relativePath
        self.size = size
        self.mtimeMs = mtimeMs
        self.deleted = deleted
        self.sha256 = sha256
        self.blockHashes = blockHashes
        self.isDirectory = isDirectory
    }

    var isDir: Bool { isDirectory == true }
}

struct SyncFolder: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var localPath: String
    var mode: SyncMode
    var peerIds: [String]
    var ignorePatterns: String
    var keepVersions: Bool
    var paused: Bool

    // Runtime state (not persisted as authoritative, updated by engine)
    var state: FolderSyncState = .upToDate
    var fileCount: Int = 0
    var totalBytes: Int64 = 0
    var progress: Double = 1.0
    var activeFileName: String? = nil
    var lastVerified: Date? = nil
    var errorMessage: String? = nil

    var monogram: String {
        let words = name.split { !$0.isLetter && !$0.isNumber }
        if words.count >= 2 {
            return String(words[0].prefix(1) + words[1].prefix(1)).uppercased()
        }
        return String(name.prefix(2)).uppercased()
    }
}

struct PeerDevice: Identifiable, Codable, Equatable {
    let id: String // MSYN-XXXX-XXXX-XXXX
    var name: String
    var platform: String // "Android", "macOS", "NAS"
    var fingerprint: String
    var staticHost: String?
    var port: Int
    /// Vrai si la fiche date de la liaison TLS (empreinte vérifiable).
    var secured: Bool? = nil

    // Runtime status
    var isOnline: Bool = false
    var currentHost: String? = nil
    var syncProgress: Double = 1.0
    var lastSeen: Date? = nil

    var monogram: String {
        if name.localizedCaseInsensitiveContains("X50") { return "X50" }
        let words = name.split { !$0.isLetter && !$0.isNumber }
        if words.count >= 2 {
            return String(words[0].prefix(1) + words[1].prefix(1)).uppercased()
        }
        return String(name.prefix(2)).uppercased()
    }
}

struct DiscoveredPeer: Identifiable, Equatable {
    let id: String
    let name: String
    let host: String
    let port: Int
    let platform: String
}

struct ConflictItem: Identifiable, Codable, Equatable {
    let id: String
    let folderId: String
    let folderName: String
    let relativePath: String
    let localPath: String
    let remotePath: String
    let localSize: Int64
    let remoteSize: Int64
    let localDate: Date
    let remoteDate: Date
    let remoteDeviceName: String
}

struct TransferEvent: Identifiable, Codable, Equatable {
    let id: String
    let timestamp: Date
    let folderName: String
    let fileName: String
    let peerName: String
    let bytes: Int64
    let isInbound: Bool
}

enum AppearancePref: String, Codable, CaseIterable, Identifiable {
    case light, dark, auto
    var id: String { rawValue }
}

enum PresenceMode: String, Codable, CaseIterable, Identifiable {
    case dock, menubar, both
    var id: String { rawValue }
}

struct AppSettings: Codable, Equatable {
    var deviceName: String = Host.current().localizedName ?? "Mac"
    var port: Int = 22840
    var enableBonjour: Bool = true
    var appearance: AppearancePref = .dark
    var presence: PresenceMode = .both
    var language: AppLanguage = .system
    var autoUpdate: Bool = true
    var launchAtLogin: Bool = false
}

enum NavSection: String, CaseIterable, Identifiable {
    case folders, devices, activity, conflicts
    var id: String { rawValue }
}

enum FolderFilter: String, CaseIterable, Identifiable {
    case all, syncing, upToDate, paused
    var id: String { rawValue }
}

enum ByteFormat {
    static func string(_ bytes: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        return f.string(fromByteCount: bytes)
    }

    static func rate(_ bytesPerSec: Double) -> String {
        let u = L10n.currentLanguage.resolvedCode == "fr" ? "o/s" : "B/s"
        if bytesPerSec < 1024 { return String(format: "%.0f \(u)", locale: Locale.current, bytesPerSec) }
        if bytesPerSec < 1024 * 1024 { return String(format: "%.1f K\(u)", locale: Locale.current, bytesPerSec / 1024) }
        return String(format: "%.1f M\(u)", locale: Locale.current, bytesPerSec / (1024 * 1024))
    }
}
