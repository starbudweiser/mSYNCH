import CoreImage
import Network
import XCTest
@testable import mSYNCH

/// Enregistre tout ce qu'un transport laisse passer.
private final class Recorder: P2PTransportDelegate {
    var connected: [String] = []
    var frames = 0
    func transportDidDiscoverPeers(_ peers: [DiscoveredPeer]) {}
    func transportDidConnectPeer(deviceId: String, fingerprint: String, hello: WireHello, host: String, pairedAs: WirePair?) { connected.append(deviceId) }
    func transportDidDisconnectPeer(deviceId: String) {}
    func transportDidReceiveIndex(from deviceId: String, index: WireIndex) { frames += 1 }
    func transportDidReceiveBlockRequest(from deviceId: String, req: WireReqBlock) { frames += 1 }
    func transportDidReceiveBlockData(from deviceId: String, block: WireBlockData) { frames += 1 }
    func transportDidRecordBytes(inbound: Int64, outbound: Int64) {}
}

@MainActor
final class SecurityTests: XCTestCase {
    private var tmp: URL!

    override func setUp() async throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("msynch-sec-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tmp)
    }

    private func identity(_ name: String) -> DeviceIdentity {
        DeviceIdentity(storageURL: tmp.appendingPathComponent("\(name).json"))
    }

    private func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }

    private func waitUntil(_ timeout: Double = 8, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            await wait(0.05)
        }
        return condition()
    }

    private func transport(_ id: DeviceIdentity, _ trust: PeerTrust, port: Int, recorder: Recorder) -> P2PTransport {
        let t = P2PTransport(identity: id, trust: trust, deviceName: "test", port: port, sharedFoldersProvider: { _ in [] })
        t.delegate = recorder
        t.start(enableBonjour: false)
        return t
    }

    private func peer(_ id: DeviceIdentity) -> PeerDevice {
        PeerDevice(id: id.deviceId, name: "p", platform: "macOS", fingerprint: id.fingerprint, staticHost: nil, port: 1, secured: true)
    }

    func testCertificateCarriesDeviceIdentity() throws {
        let id = identity("a")
        let der = try DeviceCertificate.selfSigned(key: id.privateKey, commonName: id.deviceId)
        let certificate = try XCTUnwrap(SecCertificateCreateWithData(nil, der as CFData))
        XCTAssertEqual(PeerIdentity.fingerprint(certificate: certificate), id.fingerprint)
        XCTAssertEqual(PeerIdentity.deviceId(fingerprint: id.fingerprint), id.deviceId)
        XCTAssertNotNil(PeerTLS.identity(for: id))
    }

    func testTrustDecisions() {
        let a = identity("a"), b = identity("b")
        let trust = PeerTrust()
        XCTAssertEqual(trust.evaluate(fingerprint: a.fingerprint), .refused)

        trust.update(peers: [peer(a)], revoked: [])
        XCTAssertEqual(trust.evaluate(fingerprint: a.fingerprint), .authorized(deviceId: a.deviceId))
        XCTAssertEqual(trust.evaluate(fingerprint: b.fingerprint), .refused)

        var wrongPin = peer(a)
        wrongPin.fingerprint = b.fingerprint
        trust.update(peers: [wrongPin], revoked: [])
        XCTAssertEqual(trust.evaluate(fingerprint: a.fingerprint), .refused)

        trust.update(peers: [peer(a)], revoked: [a.fingerprint])
        let token = trust.openPairing()
        XCTAssertEqual(trust.evaluate(fingerprint: a.fingerprint), .refused)
        XCTAssertEqual(trust.evaluate(fingerprint: b.fingerprint), .candidate(deviceId: b.deviceId))
        XCTAssertFalse(trust.consume(token: "0000"))
        XCTAssertTrue(trust.consume(token: token))
        XCTAssertFalse(trust.consume(token: token))
        XCTAssertEqual(trust.evaluate(fingerprint: b.fingerprint), .refused)

        let expired = trust.openPairing(validFor: -1)
        XCTAssertFalse(trust.consume(token: expired))
    }

    func testPairingURICarriesFingerprintAndTokenAndQRDecodes() throws {
        let id = identity("a")
        let token = PeerTrust().openPairing()
        let uri = id.pairingURI(deviceName: "Mac Studio", port: 22840, token: token)
        let parsed = try XCTUnwrap(DeviceIdentity.parsePairingURI(uri))
        XCTAssertEqual(parsed.fingerprint, id.fingerprint)
        XCTAssertEqual(parsed.token, token)

        let image = try XCTUnwrap(DeviceIdentity.generateQRCode(from: uri, size: 280))
        let cg = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let framed = CIImage(cgImage: cg).composited(over: CIImage(color: .white).cropped(to: CGRect(x: -30, y: -30, width: cg.width + 60, height: cg.height + 60)))
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        XCTAssertEqual((detector?.features(in: framed).first as? CIQRCodeFeature)?.messageString, uri)
    }

    func testUnknownPeerGetsNothingAndKnownPeerConnects() async {
        let server = identity("server"), client = identity("client")
        let serverTrust = PeerTrust(), clientTrust = PeerTrust()
        let serverLog = Recorder(), clientLog = Recorder()
        clientTrust.update(peers: [peer(server)], revoked: [])
        let s = transport(server, serverTrust, port: 23911, recorder: serverLog)
        let c = transport(client, clientTrust, port: 23912, recorder: clientLog)
        defer { s.stop(); c.stop() }
        await wait(0.3)

        c.connect(host: "127.0.0.1", port: 23911, expectedId: server.deviceId)
        await wait(1.5)
        XCTAssertEqual(serverLog.connected, [])
        XCTAssertEqual(clientLog.connected, [], "un inconnu ne doit recevoir aucun HELLO")

        serverTrust.update(peers: [peer(client)], revoked: [])
        c.connect(host: "127.0.0.1", port: 23911, expectedId: server.deviceId)
        let ok = await waitUntil { serverLog.connected == [client.deviceId] && clientLog.connected == [server.deviceId] }
        XCTAssertTrue(ok)
    }

    func testClientRefusesImpostorServer() async {
        let server = identity("server"), client = identity("client"), expected = identity("expected")
        let serverTrust = PeerTrust(), clientTrust = PeerTrust()
        serverTrust.update(peers: [peer(client)], revoked: [])
        clientTrust.update(peers: [peer(expected)], revoked: [])
        let serverLog = Recorder(), clientLog = Recorder()
        let s = transport(server, serverTrust, port: 23913, recorder: serverLog)
        let c = transport(client, clientTrust, port: 23914, recorder: clientLog)
        defer { s.stop(); c.stop() }
        await wait(0.3)
        c.connect(host: "127.0.0.1", port: 23913, expectedId: expected.deviceId)
        await wait(1.5)
        XCTAssertEqual(serverLog.connected, [])
        XCTAssertEqual(clientLog.connected, [])
    }

    func testWrongTokenIsRefused() async {
        let server = identity("server"), client = identity("client")
        let serverTrust = PeerTrust(), clientTrust = PeerTrust()
        clientTrust.update(peers: [peer(server)], revoked: [])
        let serverLog = Recorder(), clientLog = Recorder()
        let s = transport(server, serverTrust, port: 23915, recorder: serverLog)
        let c = transport(client, clientTrust, port: 23916, recorder: clientLog)
        defer { s.stop(); c.stop() }
        _ = serverTrust.openPairing()
        await wait(0.3)
        c.connect(host: "127.0.0.1", port: 23915, expectedId: server.deviceId, token: "deadbeef")
        await wait(1.5)
        XCTAssertEqual(serverLog.connected, [])
        XCTAssertEqual(clientLog.connected, [])
        XCTAssertEqual(serverTrust.evaluate(fingerprint: client.fingerprint), .candidate(deviceId: client.deviceId))
    }

    /// Texte clair, TLS sans certificat client et TLS 1.2 : aucun octet applicatif ne sort.
    func testPlainTextNoCertificateAndTLS12AreRejected() async {
        let server = identity("server"), client = identity("client")
        let trust = PeerTrust()
        trust.update(peers: [peer(client)], revoked: [])
        _ = trust.openPairing()
        let log = Recorder()
        let s = transport(server, trust, port: 23917, recorder: log)
        defer { s.stop() }
        await wait(0.3)

        let noCert = NWProtocolTLS.Options()
        sec_protocol_options_set_verify_block(noCert.securityProtocolOptions, { _, _, done in done(true) }, .global())
        let old = NWProtocolTLS.Options()
        sec_protocol_options_set_max_tls_protocol_version(old.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_local_identity(old.securityProtocolOptions, PeerTLS.identity(for: client)!)
        sec_protocol_options_set_verify_block(old.securityProtocolOptions, { _, _, done in done(true) }, .global())

        for params in [NWParameters.tcp, NWParameters(tls: noCert), NWParameters(tls: old)] {
            let conn = NWConnection(host: "127.0.0.1", port: 23917, using: params)
            var received = Data()
            conn.stateUpdateHandler = { state in
                if case .ready = state {
                    let hello = WireHello(protocolVersion: 2, deviceId: client.deviceId, deviceName: "x", platform: "x", fingerprint: client.fingerprint, sharedFolderIds: [], sharedFolders: [])
                    conn.send(content: try? WireProtocol.encodeFrame(type: .hello, payload: hello), completion: .idempotent)
                    conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, _ in
                        // Une alerte TLS n'est pas une donnée ; en clair on ne doit voir aucune trame mSYNCH.
                        if let data, !(data.first == 0x15) { received.append(data) }
                    }
                }
            }
            conn.start(queue: .main)
            await wait(1.2)
            XCTAssertTrue(received.isEmpty, "octets reçus : \(received.count)")
            conn.cancel()
        }
        XCTAssertEqual(log.connected, [])
        XCTAssertEqual(log.frames, 0)
    }

    // MARK: - Chemins et racine

    func testPathsCannotLeaveTheSharedFolder() throws {
        let fm = FileManager.default
        let root = tmp.appendingPathComponent("partage"), outside = tmp.appendingPathComponent("dehors")
        try fm.createDirectory(at: root.appendingPathComponent("ok"), withIntermediateDirectories: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data("secret".utf8).write(to: outside.appendingPathComponent("secret.txt"))
        try fm.createSymbolicLink(at: root.appendingPathComponent("lien"), withDestinationURL: outside)
        try fm.createSymbolicLink(at: root.appendingPathComponent("pendant"), withDestinationURL: tmp.appendingPathComponent("absent"))

        for bad in ["../dehors/secret.txt", "/etc/hosts", "ok/../../x", "lien/secret.txt", "lien", "pendant/x", ".msynch-versions/a", "a\0b", ""] {
            XCTAssertFalse(FolderIndexer.isContained(rootPath: root.path, relativePath: bad), bad)
            XCTAssertNil(FolderIndexer.readBlock(at: root.path, relativePath: bad, blockIndex: 0), bad)
            XCTAssertThrowsError(try FolderIndexer.writeFileAtomically(at: root.path, relativePath: bad, data: Data("x".utf8), mtimeMs: 1, keepVersions: false), bad)
        }
        XCTAssertTrue(FolderIndexer.isContained(rootPath: root.path, relativePath: "ok/nouveau/fichier.txt"))
        XCTAssertFalse(fm.fileExists(atPath: outside.appendingPathComponent("x").path))
        let indexed = FolderIndexer.scanFolder(at: root.path, ignoreRaw: "").map(\.relativePath)
        XCTAssertEqual(indexed, ["ok"])
    }

    // MARK: - Moteur complet

    private func engine(_ name: String, port: Int) -> SyncEngine {
        let dir = tmp.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = Store(directory: dir)
        if !FileManager.default.fileExists(atPath: dir.appendingPathComponent("state.json").path) {
            var settings = AppSettings()
            settings.port = port
            settings.enableBonjour = false
            settings.deviceName = name
            store.save(PersistedState(settings: settings, folders: [], peers: [], conflicts: [], events: []))
        }
        return SyncEngine(demoMode: false, store: store)
    }

    private func folder(_ root: URL) -> SyncFolder {
        SyncFolder(id: "f-test", name: "Essai", localPath: root.path, mode: .bidirectional, peerIds: [], ignorePatterns: IgnoreRules.defaultPatterns, keepVersions: true, paused: false)
    }

    func testPairByTokenSyncThenRevokeForGood() async throws {
        let rootA = tmp.appendingPathComponent("rootA"), rootB = tmp.appendingPathComponent("rootB")
        try FileManager.default.createDirectory(at: rootA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: rootB, withIntermediateDirectories: true)
        let payload = Data((0..<400_000).map { UInt8($0 % 251) })
        try payload.write(to: rootA.appendingPathComponent("dessin.bin"))

        let a = engine("A", port: 23921), b = engine("B", port: 23922)
        await wait(0.3)
        a.addFolder(folder(rootA))
        b.addFolder(folder(rootB))

        let token = a.beginPairing()
        b.pairDevice(id: a.identity.deviceId, name: "A", fingerprint: a.identity.fingerprint, host: "127.0.0.1", port: 23921, platform: "macOS", token: token)
        let paired = await waitUntil { a.peers.first?.isOnline == true && b.peers.first?.isOnline == true }
        XCTAssertTrue(paired)
        XCTAssertEqual(a.peers.first?.fingerprint, b.identity.fingerprint)
        a.endPairing()
        let synced = await waitUntil(12) { (try? Data(contentsOf: rootB.appendingPathComponent("dessin.bin"))) == payload }
        XCTAssertTrue(synced)

        a.removePeer(id: b.identity.deviceId)
        let dropped = await waitUntil { b.peers.first?.isOnline == false }
        XCTAssertTrue(dropped)

        // Ni nouveau jeton, ni nouvelle saisie, ni redémarrage ne le font revenir.
        let again = a.beginPairing()
        b.pairDevice(id: a.identity.deviceId, name: "A", fingerprint: a.identity.fingerprint, host: "127.0.0.1", port: 23921, platform: "macOS", token: again)
        a.pairDevice(id: b.identity.deviceId, name: "B", fingerprint: b.identity.fingerprint, host: "127.0.0.1", port: 23922)
        await wait(1.5)
        XCTAssertTrue(a.peers.isEmpty)
        XCTAssertEqual(b.peers.first?.isOnline, false)
        XCTAssertTrue(engine("A", port: 23921).revoked.contains(b.identity.deviceId))
    }

    func testTypedIdPinsFingerprintOnFirstContact() async {
        let a = engine("A", port: 23923), b = engine("B", port: 23924)
        await wait(0.3)
        b.pairDevice(id: a.identity.deviceId.lowercased(), name: "A", fingerprint: "", host: nil, port: 23923, platform: "macOS")
        XCTAssertEqual(b.peers.first?.fingerprint, "")
        a.pairDevice(id: b.identity.deviceId, name: "B", fingerprint: "", host: "127.0.0.1", port: 23924, platform: "macOS")
        // B est serveur ici : A doit avoir été saisi chez lui.
        let ok = await waitUntil { a.peers.first?.isOnline == true && b.peers.first?.isOnline == true }
        XCTAssertTrue(ok)
        XCTAssertEqual(a.peers.first?.fingerprint, b.identity.fingerprint)
        XCTAssertEqual(b.peers.first?.fingerprint, a.identity.fingerprint)
    }

    func testMissingRootSuspendsFolderWithoutRecreatingIt() async {
        let a = engine("A", port: 23925)
        let gone = tmp.appendingPathComponent("disque/absent")
        a.addFolder(folder(gone))
        XCTAssertEqual(a.folders.first?.state, .error)
        XCTAssertThrowsError(try FolderIndexer.writeFileAtomically(at: gone.path, relativePath: "x.txt", data: Data(), mtimeMs: 1, keepVersions: false))
        FolderIndexer.ensureDirectory(at: gone.path, relativePath: "sous")
        XCTAssertFalse(FileManager.default.fileExists(atPath: gone.path))
        try? FileManager.default.createDirectory(at: gone, withIntermediateDirectories: true)
        a.scanFolder(id: "f-test")
        let resumed = await waitUntil { a.folders.first?.state == .upToDate }
        XCTAssertTrue(resumed)
    }
}
