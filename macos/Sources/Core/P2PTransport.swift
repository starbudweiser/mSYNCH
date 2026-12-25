import Foundation
import Network

protocol P2PTransportDelegate: AnyObject {
    func transportDidDiscoverPeers(_ peers: [DiscoveredPeer])
    /// Pair authentifié. `pairedAs` n'est renseigné que s'il vient d'être appairé par le jeton du QR code.
    func transportDidConnectPeer(deviceId: String, fingerprint: String, hello: WireHello, host: String, pairedAs: WirePair?)
    func transportDidDisconnectPeer(deviceId: String)
    func transportDidReceiveIndex(from deviceId: String, index: WireIndex)
    func transportDidReceiveBlockRequest(from deviceId: String, req: WireReqBlock)
    func transportDidReceiveBlockData(from deviceId: String, block: WireBlockData)
    func transportDidRecordBytes(inbound: Int64, outbound: Int64)
}

/// Liaison TLS 1.3 à authentification mutuelle. Aucune donnée n'est échangée avec un pair hors liste.
final class P2PTransport {
    weak var delegate: P2PTransportDelegate?

    private final class Session {
        let connection: NWConnection
        let expectedId: String?
        var token: String?
        var fingerprint = ""
        var deviceId = ""
        var authorized = false
        var announced = false
        var pairedAs: WirePair?

        init(_ connection: NWConnection, expectedId: String?, token: String?) {
            self.connection = connection
            self.expectedId = expectedId
            self.token = token
        }
    }

    private static let maxSessions = 32
    private static let maxPairFrame = 4096
    private static let handshakeTimeout: TimeInterval = 10

    private let queue = DispatchQueue(label: "fr.stephan.msynch.p2p", qos: .userInitiated)
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var sessions: [ObjectIdentifier: Session] = [:]

    private let identity: DeviceIdentity
    private let tlsIdentity: sec_identity_t?
    private let trust: PeerTrust
    private var deviceName: String
    private var port: UInt16
    private var sharedFoldersProvider: (String) -> [WireSharedFolder]

    init(
        identity: DeviceIdentity,
        trust: PeerTrust,
        deviceName: String,
        port: Int,
        sharedFoldersProvider: @escaping (String) -> [WireSharedFolder]
    ) {
        self.identity = identity
        self.tlsIdentity = PeerTLS.identity(for: identity)
        self.trust = trust
        self.deviceName = deviceName
        self.port = UInt16(clamping: port)
        self.sharedFoldersProvider = sharedFoldersProvider
    }

    func start(enableBonjour: Bool) {
        stop()
        startListener(enableBonjour: enableBonjour)
        if enableBonjour {
            startBrowser()
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        browser?.cancel()
        browser = nil
        queue.async { [weak self] in
            self?.sessions.values.forEach { $0.connection.cancel() }
            self?.sessions.removeAll()
        }
    }

    private func startListener(enableBonjour: Bool) {
        guard let nwPort = NWEndpoint.Port(rawValue: port), let tlsIdentity else { return }
        let trust = self.trust
        let params = PeerTLS.parameters(identity: tlsIdentity, queue: queue) { fp in
            trust.evaluate(fingerprint: fp) != .refused
        }
        params.allowLocalEndpointReuse = true

        guard let l = try? NWListener(using: params, on: nwPort) else { return }
        if enableBonjour {
            let txt = NWTXTRecord([
                "id": identity.deviceId,
                "name": deviceName,
                "platform": "macOS"
            ])
            l.service = NWListener.Service(name: deviceName, type: "_msynch._tcp", txtRecord: txt)
        }

        l.newConnectionHandler = { [weak self] conn in
            guard let self, self.sessions.count < Self.maxSessions else { return conn.cancel() }
            self.run(Session(conn, expectedId: nil, token: nil))
        }
        l.start(queue: queue)
        self.listener = l
    }

    private func startBrowser() {
        let params = NWParameters()
        params.includePeerToPeer = true
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: "_msynch._tcp", domain: nil), using: params)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            var found: [DiscoveredPeer] = []
            for r in results {
                if case .service(let name, _, _, _) = r.endpoint {
                    var peerId = name
                    var platform = "LAN"
                    if case .bonjour(let txt) = r.metadata {
                        if let id = txt["id"], !id.isEmpty { peerId = id }
                        if let plat = txt["platform"], !plat.isEmpty { platform = plat }
                    }
                    if peerId == self.identity.deviceId { continue }
                    found.append(DiscoveredPeer(
                        id: peerId,
                        name: name,
                        host: "Bonjour (\(name))",
                        port: Int(self.port),
                        platform: platform
                    ))
                }
            }
            DispatchQueue.main.async {
                self.delegate?.transportDidDiscoverPeers(found)
            }
        }
        b.start(queue: queue)
        self.browser = b
    }

    func connect(host: String, port: Int, expectedId: String, token: String? = nil) {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)), let tlsIdentity else { return }
        let trust = self.trust
        let params = PeerTLS.parameters(identity: tlsIdentity, queue: queue) { fp in
            trust.evaluate(fingerprint: fp) == .authorized(deviceId: expectedId)
        }
        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: params)
        queue.async { [weak self] in
            self?.run(Session(conn, expectedId: expectedId, token: token))
        }
    }

    /// Coupe immédiatement toutes les connexions d'un appareil (dissociation).
    func disconnect(deviceId: String) {
        queue.async { [weak self] in
            self?.sessions.values.filter { $0.deviceId == deviceId }.forEach { $0.connection.cancel() }
        }
    }

    private func run(_ session: Session) {
        let conn = session.connection
        let key = ObjectIdentifier(conn)
        sessions[key] = session

        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.handshakeDone(session)
            case .waiting, .failed:
                conn.cancel()
            case .cancelled:
                self.close(key)
            default:
                break
            }
        }
        conn.start(queue: queue)
        queue.asyncAfter(deadline: .now() + Self.handshakeTimeout) { [weak session] in
            guard let session, !session.authorized else { return }
            session.connection.cancel()
        }
    }

    private func close(_ key: ObjectIdentifier) {
        guard let session = sessions.removeValue(forKey: key), session.announced else { return }
        let id = session.deviceId
        if !sessions.values.contains(where: { $0.announced && $0.deviceId == id }) {
            DispatchQueue.main.async {
                self.delegate?.transportDidDisconnectPeer(deviceId: id)
            }
        }
    }

    private func handshakeDone(_ session: Session) {
        let conn = session.connection
        guard let metadata = conn.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata else {
            return conn.cancel()
        }
        var fingerprint: String?
        sec_protocol_metadata_access_peer_certificate_chain(metadata.securityProtocolMetadata) { certificate in
            if fingerprint == nil {
                fingerprint = PeerIdentity.fingerprint(certificate: sec_certificate_copy_ref(certificate).takeRetainedValue())
            }
        }
        guard let fingerprint else { return conn.cancel() }
        session.fingerprint = fingerprint

        switch trust.evaluate(fingerprint: fingerprint) {
        case .authorized(let id):
            guard session.expectedId == nil || session.expectedId == id else { return conn.cancel() }
            session.deviceId = id
            session.authorized = true
            // Côté appelant, le jeton prouve à l'autre appareil que son QR code a été lu.
            if let token = session.token {
                send(.pair, WirePair(token: token, deviceName: deviceName, platform: "macOS"), on: session)
            }
            sendHello(on: session)
        case .candidate(let id):
            guard session.expectedId == nil else { return conn.cancel() }
            session.deviceId = id // rien n'est envoyé avant le jeton
        case .refused:
            return conn.cancel()
        }
        receiveNextFrame(on: session)
    }

    private func send<T: Encodable>(_ type: WireMessageType, _ payload: T, on session: Session) {
        if let frame = try? WireProtocol.encodeFrame(type: type, payload: payload) {
            sendRaw(frame, on: session.connection)
        }
    }

    private func sendHello(on session: Session) {
        let shared = sharedFoldersProvider(session.deviceId)
        let hello = WireHello(
            protocolVersion: WireProtocol.currentVersion,
            deviceId: identity.deviceId,
            deviceName: deviceName,
            platform: "macOS",
            fingerprint: identity.fingerprint,
            sharedFolderIds: shared.map(\.id),
            sharedFolders: shared
        )
        send(.hello, hello, on: session)
    }

    /// Le fournisseur de dossiers lit l'état du moteur : appelé depuis le fil principal.
    func broadcastHello() {
        queue.async { [weak self] in
            guard let self else { return }
            for session in self.sessions.values where session.authorized {
                self.sendHello(on: session)
            }
        }
    }

    func send<T: Encodable>(to deviceId: String, type: WireMessageType, payload: T) {
        queue.async { [weak self] in
            guard let self,
                  let session = self.sessions.values.first(where: { $0.announced && $0.deviceId == deviceId }),
                  self.trust.evaluate(fingerprint: session.fingerprint) == .authorized(deviceId: deviceId) else {
                return
            }
            self.send(type, payload, on: session)
        }
    }

    private func sendRaw(_ data: Data, on conn: NWConnection) {
        let count = Int64(data.count)
        conn.send(content: data, completion: .contentProcessed { [weak self] err in
            if err == nil {
                DispatchQueue.main.async {
                    self?.delegate?.transportDidRecordBytes(inbound: 0, outbound: count)
                }
            }
        })
    }

    private func receiveNextFrame(on session: Session) {
        let conn = session.connection
        conn.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] headerData, _, isComplete, err in
            guard let self else { return }
            if err != nil || isComplete || headerData == nil {
                conn.cancel()
                return
            }
            guard let bodyLen = WireProtocol.decodeHeader(headerData!),
                  session.authorized || bodyLen <= Self.maxPairFrame else {
                conn.cancel()
                return
            }
            conn.receive(minimumIncompleteLength: bodyLen, maximumLength: bodyLen) { [weak self] bodyData, _, isComp2, err2 in
                guard let self else { return }
                if err2 != nil || isComp2 || bodyData == nil || bodyData!.isEmpty {
                    conn.cancel()
                    return
                }
                let raw = bodyData!
                let type = WireMessageType(rawValue: raw[raw.startIndex])
                let payload = Data(raw.dropFirst())

                if !session.authorized {
                    guard type == .pair,
                          let pair = try? JSONDecoder().decode(WirePair.self, from: payload),
                          case .candidate = self.trust.evaluate(fingerprint: session.fingerprint),
                          self.trust.consume(token: pair.token) else {
                        conn.cancel()
                        return
                    }
                    self.trust.allow(deviceId: session.deviceId, fingerprint: session.fingerprint)
                    session.authorized = true
                    session.pairedAs = pair
                    self.sendHello(on: session)
                    return self.receiveNextFrame(on: session)
                }

                // La liste peut avoir changé depuis la poignée de main.
                guard self.trust.evaluate(fingerprint: session.fingerprint) == .authorized(deviceId: session.deviceId) else {
                    conn.cancel()
                    return
                }
                DispatchQueue.main.async {
                    self.delegate?.transportDidRecordBytes(inbound: Int64(4 + raw.count), outbound: 0)
                }
                if let type {
                    self.handle(type, payload, from: session)
                }
                self.receiveNextFrame(on: session)
            }
        }
    }

    private func handle(_ type: WireMessageType, _ payload: Data, from session: Session) {
        let id = session.deviceId
        switch type {
        case .hello:
            guard let hello = try? JSONDecoder().decode(WireHello.self, from: payload), hello.deviceId == id else {
                return session.connection.cancel()
            }
            session.announced = true
            let host = "\(session.connection.endpoint)"
            let fingerprint = session.fingerprint
            let paired = session.pairedAs
            session.pairedAs = nil
            session.token = nil
            DispatchQueue.main.async {
                self.delegate?.transportDidConnectPeer(deviceId: id, fingerprint: fingerprint, hello: hello, host: host, pairedAs: paired)
            }
        case .index:
            if session.announced, let index = try? JSONDecoder().decode(WireIndex.self, from: payload) {
                DispatchQueue.main.async { self.delegate?.transportDidReceiveIndex(from: id, index: index) }
            }
        case .reqBlock:
            if session.announced, let req = try? JSONDecoder().decode(WireReqBlock.self, from: payload) {
                DispatchQueue.main.async { self.delegate?.transportDidReceiveBlockRequest(from: id, req: req) }
            }
        case .blockData:
            if session.announced, let block = try? JSONDecoder().decode(WireBlockData.self, from: payload) {
                DispatchQueue.main.async { self.delegate?.transportDidReceiveBlockData(from: id, block: block) }
            }
        case .ping:
            sendRaw(WireProtocol.encodeSimple(type: .pong), on: session.connection)
        case .pong, .pair:
            break
        }
    }
}
