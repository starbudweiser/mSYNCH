import CryptoKit
import Foundation
import Network
import Security

/// Identité TLS d'un pair : empreinte = SHA-256 de la clé publique P-256 (X||Y, 64 octets),
/// identifiant MSYN = 60 premiers bits de cette empreinte. Même calcul sur Android (PeerSecurity.kt).
enum PeerIdentity {
    static func fingerprint(rawPublicKey: Data) -> String {
        SHA256.hash(data: rawPublicKey).map { String(format: "%02x", $0) }.joined()
    }

    static func deviceId(fingerprint: String) -> String? {
        var bytes = Data()
        var index = fingerprint.startIndex
        while bytes.count < 12, let next = fingerprint.index(index, offsetBy: 2, limitedBy: fingerprint.endIndex) {
            guard let byte = UInt8(fingerprint[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return bytes.count == 12 ? DeviceIdentity.formatDeviceId(from: bytes) : nil
    }

    static func fingerprint(certificate: SecCertificate) -> String? {
        guard let key = SecCertificateCopyKey(certificate),
              let external = SecKeyCopyExternalRepresentation(key, nil) as Data?,
              external.count == 65, external.first == 0x04 else { return nil }
        return fingerprint(rawPublicKey: external.dropFirst())
    }

    static func isValidDeviceId(_ id: String) -> Bool {
        id.range(of: "^MSYN-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$", options: .regularExpression) != nil
    }
}

/// Certificat X.509 auto-signé, construit en mémoire : rien n'est écrit dans le trousseau.
enum DeviceCertificate {
    private static func der(_ tag: UInt8, _ content: Data) -> Data {
        var out = Data([tag])
        if content.count < 128 {
            out.append(UInt8(content.count))
        } else {
            var length = withUnsafeBytes(of: UInt32(content.count).bigEndian) { Data($0) }
            while length.first == 0 { length.removeFirst() }
            out.append(0x80 | UInt8(length.count))
            out.append(length)
        }
        out.append(content)
        return out
    }

    private static func sequence(_ parts: Data...) -> Data { der(0x30, parts.reduce(Data(), +)) }

    static func selfSigned(key: P256.Signing.PrivateKey, commonName: String) throws -> Data {
        let ecdsaWithSHA256 = sequence(der(0x06, Data([0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x04, 0x03, 0x02])))
        let name = sequence(der(0x31, sequence(der(0x06, Data([0x55, 0x04, 0x03])), der(0x0C, Data(commonName.utf8)))))
        let validity = sequence(der(0x17, Data("200101000000Z".utf8)), der(0x18, Data("99991231235959Z".utf8)))
        let serial = Data([0x01]) + SHA256.hash(data: key.publicKey.rawRepresentation).prefix(8)
        let tbs = sequence(
            der(0xA0, der(0x02, Data([0x02]))),
            der(0x02, serial),
            ecdsaWithSHA256,
            name,
            validity,
            name,
            key.publicKey.derRepresentation
        )
        let signature = try key.signature(for: tbs).derRepresentation
        return sequence(tbs, ecdsaWithSHA256, der(0x03, Data([0x00]) + signature))
    }
}

enum PeerVerdict: Equatable {
    /// Pair inscrit dans la liste des appareils autorisés.
    case authorized(deviceId: String)
    /// Inconnu, toléré le temps de présenter le jeton du QR code affiché.
    case candidate(deviceId: String)
    case refused
}

/// Liste des appareils autorisés, consultée par le transport à chaque connexion et à chaque trame.
final class PeerTrust: @unchecked Sendable {
    private let lock = NSLock()
    private var allowed: [String: String] = [:] // deviceId -> empreinte épinglée ("" = épinglage par identifiant)
    private var revoked: Set<String> = []       // identifiants et empreintes dissociés
    private var pairingToken: String?
    private var pairingExpiry = Date.distantPast

    func update(peers: [PeerDevice], revoked: [String]) {
        lock.lock(); defer { lock.unlock() }
        self.revoked = Set(revoked)
        var map: [String: String] = [:]
        for peer in peers {
            // Une fiche d'avant TLS porte une empreinte sans valeur : seul l'identifiant fait foi.
            map[peer.id] = peer.secured == true ? peer.fingerprint.lowercased() : ""
        }
        allowed = map
    }

    func allow(deviceId: String, fingerprint: String) {
        lock.lock(); defer { lock.unlock() }
        guard !revoked.contains(deviceId), !revoked.contains(fingerprint) else { return }
        allowed[deviceId] = fingerprint
    }

    func openPairing(validFor seconds: TimeInterval = 600) -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        precondition(SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess)
        let token = bytes.map { String(format: "%02x", $0) }.joined()
        lock.lock(); defer { lock.unlock() }
        pairingToken = token
        pairingExpiry = Date().addingTimeInterval(seconds)
        return token
    }

    func closePairing() {
        lock.lock(); defer { lock.unlock() }
        pairingToken = nil
    }

    /// Vrai une seule fois pour le bon jeton non expiré.
    func consume(token: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let expected = pairingToken, Date() < pairingExpiry, token == expected else { return false }
        pairingToken = nil
        return true
    }

    func evaluate(fingerprint: String) -> PeerVerdict {
        guard let id = PeerIdentity.deviceId(fingerprint: fingerprint) else { return .refused }
        lock.lock(); defer { lock.unlock() }
        if revoked.contains(id) || revoked.contains(fingerprint) { return .refused }
        if let pin = allowed[id] {
            // Un QR code ne porte parfois qu'un préfixe d'empreinte (au moins 128 bits).
            if pin.isEmpty || (pin.count >= 32 && fingerprint.hasPrefix(pin)) { return .authorized(deviceId: id) }
        }
        if pairingToken != nil && Date() < pairingExpiry { return .candidate(deviceId: id) }
        return .refused
    }
}

enum PeerTLS {
    static func identity(for device: DeviceIdentity) -> sec_identity_t? {
        guard let der = try? DeviceCertificate.selfSigned(key: device.privateKey, commonName: device.deviceId),
              let certificate = SecCertificateCreateWithData(nil, der as CFData),
              let key = SecKeyCreateWithData(device.privateKey.x963Representation as CFData, [
                  kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
                  kSecAttrKeyClass: kSecAttrKeyClassPrivate
              ] as CFDictionary, nil),
              let identity = SecIdentityCreate(nil, certificate, key) else { return nil }
        return sec_identity_create(identity)
    }

    static func fingerprint(of trust: SecTrust) -> String? {
        guard let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first else { return nil }
        return PeerIdentity.fingerprint(certificate: leaf)
    }

    /// TLS 1.3 uniquement, certificat exigé des deux côtés, sans reprise de session.
    static func parameters(identity: sec_identity_t, queue: DispatchQueue, accept: @escaping (String) -> Bool) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let options = tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv13)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv13)
        sec_protocol_options_set_local_identity(options, identity)
        sec_protocol_options_set_peer_authentication_required(options, true)
        sec_protocol_options_set_tls_resumption_enabled(options, false)
        sec_protocol_options_set_tls_tickets_enabled(options, false)
        sec_protocol_options_set_verify_block(options, { _, secTrust, complete in
            let trust = sec_trust_copy_ref(secTrust).takeRetainedValue()
            guard let fp = PeerTLS.fingerprint(of: trust) else { return complete(false) }
            complete(accept(fp))
        }, queue)
        return NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
    }
}
