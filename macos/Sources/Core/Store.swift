import Foundation

struct PersistedState: Codable {
    var settings: AppSettings
    var folders: [SyncFolder]
    var peers: [PeerDevice]
    var conflicts: [ConflictItem]
    var events: [TransferEvent]
    /// Identifiants et empreintes des appareils dissociés, refusés définitivement.
    var revoked: [String]? = nil
}

final class Store: Sendable {
    let baseDir: URL
    private let stateURL: URL
    private let indexesURL: URL
    let identityURL: URL

    init(isDevBuild: Bool = Store.detectDevBuild(), directory: URL? = nil) {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dirName = isDevBuild ? "mSYNCH.dev" : "mSYNCH"
        self.baseDir = directory ?? appSupport.appendingPathComponent(dirName, isDirectory: true)
        self.stateURL = baseDir.appendingPathComponent("state.json")
        self.indexesURL = baseDir.appendingPathComponent("indexes.json")
        self.identityURL = baseDir.appendingPathComponent("identity.json")
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
    }

    static func detectDevBuild() -> Bool {
        if let bid = Bundle.main.bundleIdentifier, bid.hasSuffix(".dev") { return true }
        if CommandLine.arguments.contains("--dev") { return true }
        return false
    }

    func load() -> PersistedState {
        guard let data = try? Data(contentsOf: stateURL),
              let decoded = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            return PersistedState(
                settings: AppSettings(),
                folders: [],
                peers: [],
                conflicts: [],
                events: []
            )
        }
        return decoded
    }

    func save(_ state: PersistedState) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(state) {
            try? data.write(to: stateURL, options: .atomic)
        }
    }

    func loadIndexes() -> [String: [FileIndexEntry]] {
        guard let data = try? Data(contentsOf: indexesURL),
              let decoded = try? JSONDecoder().decode([String: [FileIndexEntry]].self, from: data) else {
            return [:]
        }
        return decoded
    }

    func saveIndexes(_ indexes: [String: [FileIndexEntry]]) {
        if let data = try? JSONEncoder().encode(indexes) {
            try? data.write(to: indexesURL, options: .atomic)
        }
    }
}
