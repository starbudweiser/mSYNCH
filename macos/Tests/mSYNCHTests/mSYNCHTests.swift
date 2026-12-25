import XCTest
@testable import mSYNCH

final class mSYNCHTests: XCTestCase {
    func testAllFourLanguagesHaveIdenticalKeys() {
        let frKeys = L10n.allKeys(for: "fr")
        XCTAssertFalse(frKeys.isEmpty)
        for code in ["en", "es", "it"] {
            let keys = L10n.allKeys(for: code)
            XCTAssertEqual(frKeys, keys, "Key mismatch in language \(code)")
        }
        XCTAssertTrue(frKeys.contains("about.support"))
        XCTAssertTrue(frKeys.contains("upd.auto"))
    }

    func testDeviceIdAndPairingURIRoundTrip() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("msynch-test-id-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let id = DeviceIdentity(storageURL: tmp)
        XCTAssertTrue(id.deviceId.hasPrefix("MSYN-"))
        XCTAssertEqual(id.deviceId.count, 19)

        let uri = id.pairingURI(deviceName: "Mac Studio", port: 22840)
        let parsed = DeviceIdentity.parsePairingURI(uri)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.deviceId, id.deviceId)
        XCTAssertEqual(parsed?.name, "Mac Studio")
        XCTAssertEqual(parsed?.port, 22840)
    }

    func testIgnoreRules() {
        let rules = IgnoreRules(raw: ".DS_Store, *.tmp, cache")
        XCTAssertTrue(rules.shouldIgnore(relativePath: ".DS_Store"))
        XCTAssertTrue(rules.shouldIgnore(relativePath: "sub/note.tmp"))
        XCTAssertTrue(rules.shouldIgnore(relativePath: "cache/file.png"))
        XCTAssertFalse(rules.shouldIgnore(relativePath: "dessins/planche_01.kra"))
    }

    func testWireProtocolFraming() throws {
        let hello = WireHello(
            protocolVersion: 1,
            deviceId: "MSYN-AAAA-BBBB-CCCC",
            deviceName: "Huion X50",
            platform: "Android",
            fingerprint: "deadbeef",
            sharedFolderIds: ["f1"],
            sharedFolders: [WireSharedFolder(id: "f1", name: "Croquis", mode: "bidirectional", fileCount: 12, totalBytes: 4096)]
        )
        let frame = try WireProtocol.encodeFrame(type: .hello, payload: hello)
        let bodyLen = WireProtocol.decodeHeader(frame)
        XCTAssertEqual(bodyLen, frame.count - 4)
        XCTAssertEqual(frame[4], WireMessageType.hello.rawValue)
        let decoded = try JSONDecoder().decode(WireHello.self, from: frame.dropFirst(5))
        XCTAssertEqual(decoded, hello)
    }

    func testFolderIndexerAndAtomicWrite() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("msynch-idx-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let payload = Data(repeating: 0x42, count: FolderIndexer.blockSize + 1024)
        try FolderIndexer.writeFileAtomically(
            at: dir.path,
            relativePath: "art/sketch.kra",
            data: payload,
            mtimeMs: 1_700_000_000_000,
            keepVersions: true
        )

        let entries = FolderIndexer.scanFolder(at: dir.path, ignoreRaw: IgnoreRules.defaultPatterns)
        let files = entries.filter { !$0.isDir }
        let dirs = entries.filter { $0.isDir }
        XCTAssertEqual(dirs.map(\.relativePath), ["art"])
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(files[0].relativePath, "art/sketch.kra")
        XCTAssertEqual(files[0].blockHashes.count, 2)

        let b0 = FolderIndexer.readBlock(at: dir.path, relativePath: "art/sketch.kra", blockIndex: 0)
        let b1 = FolderIndexer.readBlock(at: dir.path, relativePath: "art/sketch.kra", blockIndex: 1)
        XCTAssertEqual(b0?.count, FolderIndexer.blockSize)
        XCTAssertEqual(b1?.count, 1024)
    }

    func testOlderRemoteVersionIsNotNewer() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("msynch-new-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FolderIndexer.writeFileAtomically(at: dir.path, relativePath: "a.txt", data: Data("a".utf8), mtimeMs: 1_700_000_000_000, keepVersions: false)
        XCTAssertFalse(FolderIndexer.isRemoteNewer(at: dir.path, relativePath: "a.txt", remoteMtimeMs: 1_699_999_000_000))
        XCTAssertFalse(FolderIndexer.isRemoteNewer(at: dir.path, relativePath: "a.txt", remoteMtimeMs: 1_700_000_000_000))
        XCTAssertTrue(FolderIndexer.isRemoteNewer(at: dir.path, relativePath: "a.txt", remoteMtimeMs: 1_700_000_001_000))
        XCTAssertTrue(FolderIndexer.isRemoteNewer(at: dir.path, relativePath: "absent.txt", remoteMtimeMs: 1))
    }

    func testRecursiveSubfoldersAccentsAndPackages() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("msynch-rec-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        // Sous-dossiers imbriqués, accents NFD, paquet macOS (.rtfd), dossier vide et métadonnées ignorées
        try FolderIndexer.writeFileAtomically(
            at: dir.path,
            relativePath: "BD/Gaston Lagaffe/01 - Premie\u{0300}res gaffes.kepub.epub",
            data: Data("gaston".utf8),
            mtimeMs: 1_700_000_000_000,
            keepVersions: false
        )
        try FolderIndexer.writeFileAtomically(
            at: dir.path,
            relativePath: "Notes.rtfd/chapitre1.txt",
            data: Data("hello".utf8),
            mtimeMs: 1_700_000_000_000,
            keepVersions: false
        )
        try fm.createDirectory(at: dir.appendingPathComponent("Vide/SousVide"), withIntermediateDirectories: true)
        try Data("junk".utf8).write(to: dir.appendingPathComponent("BD/._hidden"))

        let entries = FolderIndexer.scanFolder(at: dir.path, ignoreRaw: IgnoreRules.defaultPatterns)
        let filePaths = entries.filter { !$0.isDir }.map(\.relativePath)
        let dirPaths = entries.filter { $0.isDir }.map(\.relativePath)

        XCTAssertEqual(filePaths, [
            "BD/Gaston Lagaffe/01 - Premières gaffes.kepub.epub",
            "Notes.rtfd/chapitre1.txt"
        ])
        XCTAssertTrue(dirPaths.contains("BD/Gaston Lagaffe"))
        XCTAssertTrue(dirPaths.contains("Notes.rtfd"))
        XCTAssertTrue(dirPaths.contains("Vide/SousVide"))

        // Vérifie la lecture par chemin NFC sur fichier NFD
        let block = FolderIndexer.readBlock(
            at: dir.path,
            relativePath: "BD/Gaston Lagaffe/01 - Premières gaffes.kepub.epub",
            blockIndex: 0
        )
        XCTAssertEqual(block, Data("gaston".utf8))

        // Vérifie conflictFilePath sur un sous-dossier sans préfixe CWD
        let conflict = FolderIndexer.conflictFilePath(relativePath: "BD/Gaston Lagaffe/tome1.epub", remoteDeviceName: "Huion X50")
        XCTAssertTrue(conflict.hasPrefix("BD/Gaston Lagaffe/tome1.sync-conflict-"))
        XCTAssertTrue(conflict.hasSuffix("-Huion_X50.epub"))
    }
}
