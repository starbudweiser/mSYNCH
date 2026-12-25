import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import CryptoKit
import Foundation

struct DeviceIdentityData: Codable {
    let privateKeyRaw: Data
    let deviceId: String
    let fingerprint: String
}

struct PairingURI: Equatable {
    let deviceId: String
    let fingerprint: String
    let name: String
    let host: String?
    let port: Int
    var token: String? = nil
}

final class DeviceIdentity {
    let deviceId: String
    let fingerprint: String
    let privateKey: P256.Signing.PrivateKey

    init(storageURL: URL) {
        if let data = try? Data(contentsOf: storageURL),
           let decoded = try? JSONDecoder().decode(DeviceIdentityData.self, from: data),
           let key = try? P256.Signing.PrivateKey(rawRepresentation: decoded.privateKeyRaw) {
            self.privateKey = key
            self.deviceId = decoded.deviceId
            self.fingerprint = decoded.fingerprint
        } else {
            let key = P256.Signing.PrivateKey()
            let pubHash = SHA256.hash(data: key.publicKey.rawRepresentation)
            let fp = pubHash.map { String(format: "%02x", $0) }.joined()
            let devId = DeviceIdentity.formatDeviceId(from: Data(pubHash))
            self.privateKey = key
            self.deviceId = devId
            self.fingerprint = fp

            let saved = DeviceIdentityData(
                privateKeyRaw: key.rawRepresentation,
                deviceId: devId,
                fingerprint: fp
            )
            if let encoded = try? JSONEncoder().encode(saved) {
                try? FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? encoded.write(to: storageURL, options: .atomic)
            }
        }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storageURL.path)
    }

    static func formatDeviceId(from hash: Data) -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var chars: [Character] = []
        for byte in hash.prefix(12) {
            chars.append(alphabet[Int(byte) % alphabet.count])
        }
        let s = String(chars)
        let p1 = s.prefix(4)
        let p2 = s.dropFirst(4).prefix(4)
        let p3 = s.dropFirst(8).prefix(4)
        return "MSYN-\(p1)-\(p2)-\(p3)"
    }

    func pairingURI(deviceName: String, port: Int, token: String? = nil) -> String {
        var comps = URLComponents()
        comps.scheme = "msynch"
        comps.host = "pair"
        var items = [
            URLQueryItem(name: "id", value: deviceId),
            URLQueryItem(name: "fp", value: fingerprint),
            URLQueryItem(name: "name", value: deviceName),
            URLQueryItem(name: "port", value: String(port))
        ]
        if let ip = Self.localIPv4Address() {
            items.append(URLQueryItem(name: "host", value: ip))
        }
        if let token {
            items.append(URLQueryItem(name: "token", value: token))
        }
        comps.queryItems = items
        return comps.string ?? "msynch://pair?id=\(deviceId)&port=\(port)"
    }

    static func parsePairingURI(_ raw: String) -> PairingURI? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: trimmed),
              comps.scheme == "msynch",
              comps.host == "pair",
              let items = comps.queryItems else {
            return nil
        }
        let dict = Dictionary(items.compactMap { item -> (String, String)? in
            guard let v = item.value else { return nil }
            return (item.name, v)
        }, uniquingKeysWith: { first, _ in first })
        guard let id = dict["id"], !id.isEmpty else { return nil }
        let fp = dict["fp"] ?? ""
        let name = dict["name"] ?? id
        let host = dict["host"]
        let port = Int(dict["port"] ?? "") ?? 22840
        return PairingURI(deviceId: id, fingerprint: fp, name: name, host: host, port: port, token: dict["token"])
    }

    static func generateQRCode(from text: String, size: CGFloat = 200) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaleX = size / output.extent.size.width
        let scaleY = size / output.extent.size.height
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        let rep = NSCIImageRep(ciImage: scaled)
        let img = NSImage(size: rep.size)
        img.addRepresentation(rep)
        return img
    }

    static func localIPv4Address() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "en1" || name.hasPrefix("en") {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(
                        interface.ifa_addr,
                        socklen_t(interface.ifa_addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    let ip = String(cString: hostname)
                    if !ip.hasPrefix("127.") && !ip.hasPrefix("169.254.") {
                        address = ip
                        if name == "en0" { break }
                    }
                }
            }
        }
        return address
    }
}
