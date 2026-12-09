import Foundation
import Network

protocol P2PTransportDelegate: AnyObject {
    func transportDidDiscoverPeers(_ peers: [DiscoveredPeer])
    func transportDidConnectPeer(deviceId: String, hello: WireHello, host: String)
    func transportDidDisconnectPeer(deviceId: String)
    func transportDidReceiveIndex(from deviceId: String, index: WireIndex)
    func transportDidReceiveBlockRequest(from deviceId: String, req: WireReqBlock)
    func transportDidReceiveBlockData(from deviceId: String, block: WireBlockData)
    func transportDidRecordBytes(inbound: Int64, outbound: Int64)
}

final class P2PTransport {
    weak var delegate: P2PTransportDelegate?

    private let queue = DispatchQueue(label: "fr.stephan.msynch.p2p", qos: .userInitiated)
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var connections: [String: NWConnection] = [:] // keyed by remote deviceId
    private var pendingConnections: [ObjectIdentifier: NWConnection] = [:]

    private let identity: DeviceIdentity
    private var deviceName: String
    private var port: UInt16
    private var sharedFoldersProvider: () -> [WireSharedFolder]

    init(
        identity: DeviceIdentity,
        deviceName: String,
        port: Int,
        sharedFoldersProvider: @escaping () -> [WireSharedFolder]
    ) {
        self.identity = identity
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
            self?.connections.values.forEach { $0.cancel() }
            self?.connections.removeAll()
            self?.pendingConnections.values.forEach { $0.cancel() }
            self?.pendingConnections.removeAll()
        }
    }

    private func startListener(enableBonjour: Bool) {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
        let params = NWParameters.tcp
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
            self?.acceptConnection(conn)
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

    func connect(host: String, port: Int) {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { return }
        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        acceptConnection(conn)
    }

    private func acceptConnection(_ conn: NWConnection) {
        let key = ObjectIdentifier(conn)
        pendingConnections[key] = conn

        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.sendHello(on: conn)
                self.receiveNextFrame(on: conn, remoteDeviceId: nil)
            case .failed, .cancelled:
                self.pendingConnections.removeValue(forKey: key)
                if let entry = self.connections.first(where: { $0.value === conn }) {
                    self.connections.removeValue(forKey: entry.key)
                    DispatchQueue.main.async {
                        self.delegate?.transportDidDisconnectPeer(deviceId: entry.key)
                    }
                }
            default:
                break
            }
        }
        conn.start(queue: queue)
    }

    private func sendHello(on conn: NWConnection) {
        let shared = sharedFoldersProvider()
        let hello = WireHello(
            protocolVersion: WireProtocol.currentVersion,
            deviceId: identity.deviceId,
            deviceName: deviceName,
            platform: "macOS",
            fingerprint: identity.fingerprint,
            sharedFolderIds: shared.map(\.id),
            sharedFolders: shared
        )
        if let frame = try? WireProtocol.encodeFrame(type: .hello, payload: hello) {
            sendRaw(frame, on: conn)
        }
    }

    func broadcastHello() {
        queue.async { [weak self] in
            guard let self else { return }
            for conn in self.connections.values {
                self.sendHello(on: conn)
            }
        }
    }

    func send<T: Encodable>(to deviceId: String, type: WireMessageType, payload: T) {
        queue.async { [weak self] in
            guard let conn = self?.connections[deviceId],
                  let frame = try? WireProtocol.encodeFrame(type: type, payload: payload) else {
                return
            }
            self?.sendRaw(frame, on: conn)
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

    private func receiveNextFrame(on conn: NWConnection, remoteDeviceId: String?) {
        conn.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] headerData, _, isComplete, err in
            guard let self else { return }
            if err != nil || isComplete || headerData == nil {
                conn.cancel()
                return
            }
            guard let bodyLen = WireProtocol.decodeHeader(headerData!) else {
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
                let typeByte = raw[raw.startIndex]
                let payload = raw.dropFirst()
                var currentId = remoteDeviceId

                DispatchQueue.main.async {
                    self.delegate?.transportDidRecordBytes(inbound: Int64(4 + raw.count), outbound: 0)
                }

                if let msgType = WireMessageType(rawValue: typeByte) {
                    switch msgType {
                    case .hello:
                        if let hello = try? JSONDecoder().decode(WireHello.self, from: payload) {
                            currentId = hello.deviceId
                            self.pendingConnections.removeValue(forKey: ObjectIdentifier(conn))
                            self.connections[hello.deviceId] = conn
                            let hostDesc = "\(conn.endpoint)"
                            DispatchQueue.main.async {
                                self.delegate?.transportDidConnectPeer(deviceId: hello.deviceId, hello: hello, host: hostDesc)
                            }
                        }
                    case .index:
                        if let id = currentId,
                           let idx = try? JSONDecoder().decode(WireIndex.self, from: payload) {
                            DispatchQueue.main.async {
                                self.delegate?.transportDidReceiveIndex(from: id, index: idx)
                            }
                        }
                    case .reqBlock:
                        if let id = currentId,
                           let req = try? JSONDecoder().decode(WireReqBlock.self, from: payload) {
                            DispatchQueue.main.async {
                                self.delegate?.transportDidReceiveBlockRequest(from: id, req: req)
                            }
                        }
                    case .blockData:
                        if let id = currentId,
                           let blk = try? JSONDecoder().decode(WireBlockData.self, from: payload) {
                            DispatchQueue.main.async {
                                self.delegate?.transportDidReceiveBlockData(from: id, block: blk)
                            }
                        }
                    case .ping:
                        self.sendRaw(WireProtocol.encodeSimple(type: .pong), on: conn)
                    case .pong:
                        break
                    }
                }
                self.receiveNextFrame(on: conn, remoteDeviceId: currentId)
            }
        }
    }
}
