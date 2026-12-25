import Foundation

enum WireMessageType: UInt8 {
    case hello = 0x01
    case index = 0x02
    case reqBlock = 0x03
    case blockData = 0x04
    case ping = 0x05
    case pong = 0x06
    case pair = 0x07
}

struct WireSharedFolder: Codable, Equatable {
    let id: String
    let name: String
    let mode: String
    let fileCount: Int
    let totalBytes: Int64
}

struct WireHello: Codable, Equatable {
    let protocolVersion: Int
    let deviceId: String
    let deviceName: String
    let platform: String
    let fingerprint: String
    let sharedFolderIds: [String]
    let sharedFolders: [WireSharedFolder]?
}

/// Première trame d'un appareil qui vient de scanner le QR code.
struct WirePair: Codable, Equatable {
    let token: String
    let deviceName: String
    let platform: String
}

struct WireIndex: Codable, Equatable {
    let folderId: String
    let entries: [FileIndexEntry]
}

struct WireReqBlock: Codable, Equatable {
    let folderId: String
    let relativePath: String
    let blockIndex: Int
}

struct WireBlockData: Codable, Equatable {
    let folderId: String
    let relativePath: String
    let blockIndex: Int
    let sha256: String
    let dataBase64: String
}

enum WireProtocol {
    static let currentVersion = 2
    static let maxFrameSize = 16 * 1024 * 1024 // 16 MiB

    static func encodeFrame<T: Encodable>(type: WireMessageType, payload: T) throws -> Data {
        let body = try JSONEncoder().encode(payload)
        var frame = Data(capacity: 5 + body.count)
        var len = UInt32(1 + body.count).bigEndian
        frame.append(Data(bytes: &len, count: 4))
        frame.append(type.rawValue)
        frame.append(body)
        return frame
    }

    static func encodeSimple(type: WireMessageType) -> Data {
        var frame = Data(capacity: 5)
        var len = UInt32(1).bigEndian
        frame.append(Data(bytes: &len, count: 4))
        frame.append(type.rawValue)
        return frame
    }

    static func decodeHeader(_ data: Data) -> Int? {
        guard data.count >= 4 else { return nil }
        let len = data.withUnsafeBytes { ptr -> UInt32 in
            let raw = ptr.load(as: UInt32.self)
            return UInt32(bigEndian: raw)
        }
        guard len >= 1, len <= UInt32(maxFrameSize) else { return nil }
        return Int(len)
    }
}
