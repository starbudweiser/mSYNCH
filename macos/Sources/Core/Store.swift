import Foundation

struct PersistedState: Codable {
    var settings: AppSettings
    var folders: [SyncFolder]
    var peers: [PeerDevice]
    var conflicts: [ConflictItem]
    var events: [TransferEvent]
}

final class Store {
    let baseDir: URL
    private let stateURL: URL
    let identityURL: URL

    init(isDevBuild: Bool = Store.detectDevBuild()) {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dirName = isDevBuild ? "mSYNCH.dev" : "mSYNCH"
        self.baseDir = appSupport.appendingPathComponent(dirName, isDirectory: true)
        self.stateURL = baseDir.appendingPathComponent("state.json")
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
}
