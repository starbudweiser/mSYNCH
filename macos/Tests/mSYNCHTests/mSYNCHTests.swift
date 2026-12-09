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
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].relativePath, "art/sketch.kra")
        XCTAssertEqual(entries[0].blockHashes.count, 2)

        let b0 = FolderIndexer.readBlock(at: dir.path, relativePath: "art/sketch.kra", blockIndex: 0)
        let b1 = FolderIndexer.readBlock(at: dir.path, relativePath: "art/sketch.kra", blockIndex: 1)
        XCTAssertEqual(b0?.count, FolderIndexer.blockSize)
        XCTAssertEqual(b1?.count, 1024)
    }
}
