import CryptoKit
import Foundation

enum FolderIndexer {
    static let blockSize = 128 * 1024 // 128 KiB (identique sur Android)

    static func isSafeRelativePath(_ relativePath: String) -> Bool {
        if relativePath.isEmpty || relativePath.hasPrefix("/") { return false }
        let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false)
        return !parts.contains("..") && !parts.contains(".") && !parts.contains("")
    }

    static func scanFolder(at rootPath: String, ignoreRaw: String, previous: [FileIndexEntry] = []) -> [FileIndexEntry] {
        let fm = FileManager.default
        let rootURL = URL(fileURLWithPath: rootPath).resolvingSymlinksInPath().standardizedFileURL
        var isRootDir: ObjCBool = false
        guard fm.fileExists(atPath: rootURL.path, isDirectory: &isRootDir), isRootDir.boolValue else {
            return []
        }

        let rules = IgnoreRules(raw: ignoreRaw)
        let prevMap = Dictionary(
            previous.map { ($0.relativePath.precomposedStringWithCanonicalMapping, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        var entries: [FileIndexEntry] = []
        var visitedDirs: Set<String> = [rootURL.path]

        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .fileSizeKey,
            .contentModificationDateKey
        ]

        func walk(dirURL: URL, relPrefix: String) {
            guard let children = try? fm.contentsOfDirectory(
                at: dirURL,
                includingPropertiesForKeys: keys,
                options: []
            ) else {
                return
            }

            for child in children {
                let rawName = child.lastPathComponent
                let normName = rawName.precomposedStringWithCanonicalMapping
                let relPath = relPrefix.isEmpty ? normName : "\(relPrefix)/\(normName)"

                if rules.shouldIgnore(relativePath: relPath) || rules.shouldIgnore(relativePath: rawName) {
                    continue
                }

                let resolved = child.resolvingSymlinksInPath().standardizedFileURL
                var isDirFlag: ObjCBool = false
                guard fm.fileExists(atPath: resolved.path, isDirectory: &isDirFlag) else {
                    continue
                }

                if isDirFlag.boolValue {
                    // Évite les boucles de liens symboliques tout en parcourant tous les sous-dossiers (y compris paquets)
                    guard visitedDirs.insert(resolved.path).inserted else { continue }
                    let mtimeMs = Int64(((try? resolved.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0) * 1000)
                    entries.append(FileIndexEntry(
                        relativePath: relPath,
                        size: 0,
                        mtimeMs: mtimeMs,
                        deleted: false,
                        sha256: "",
                        blockHashes: [],
                        isDirectory: true
                    ))
                    walk(dirURL: resolved, relPrefix: relPath)
                } else {
                    guard let values = try? resolved.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
                          values.isRegularFile == true else {
                        continue
                    }
                    let size = Int64(values.fileSize ?? 0)
                    let mtimeMs = Int64((values.contentModificationDate?.timeIntervalSince1970 ?? 0) * 1000)

                    if let cached = prevMap[relPath], !cached.isDir, cached.size == size, cached.mtimeMs == mtimeMs, !cached.deleted {
                        entries.append(cached)
                    } else if let (fileHash, blockHashes) = hashFile(at: resolved) {
                        entries.append(FileIndexEntry(
                            relativePath: relPath,
                            size: size,
                            mtimeMs: mtimeMs,
                            deleted: false,
                            sha256: fileHash,
                            blockHashes: blockHashes,
                            isDirectory: nil
                        ))
                    }
                }
            }
        }

        walk(dirURL: rootURL, relPrefix: "")
        return entries.sorted { $0.relativePath < $1.relativePath }
    }

    static func hashFile(at url: URL) -> (String, [String])? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        var wholeHasher = SHA256()
        var blockHashes: [String] = []

        while true {
            let chunk = (try? handle.read(upToCount: blockSize)) ?? Data()
            if chunk.isEmpty { break }
            wholeHasher.update(data: chunk)
            let bh = SHA256.hash(data: chunk).map { String(format: "%02x", $0) }.joined()
            blockHashes.append(bh)
        }

        let wholeHash = wholeHasher.finalize().map { String(format: "%02x", $0) }.joined()
        return (wholeHash, blockHashes)
    }

    static func resolveExistingFileURL(rootPath: String, relativePath: String) -> URL? {
        guard isSafeRelativePath(relativePath) else { return nil }
        let fm = FileManager.default
        let rootURL = URL(fileURLWithPath: rootPath)
        let direct = rootURL.appendingPathComponent(relativePath)
        if fm.fileExists(atPath: direct.path) { return direct }
        let nfc = rootURL.appendingPathComponent(relativePath.precomposedStringWithCanonicalMapping)
        if fm.fileExists(atPath: nfc.path) { return nfc }
        let nfd = rootURL.appendingPathComponent(relativePath.decomposedStringWithCanonicalMapping)
        if fm.fileExists(atPath: nfd.path) { return nfd }
        return nil
    }

    static func readBlock(at rootPath: String, relativePath: String, blockIndex: Int) -> Data? {
        guard blockIndex >= 0,
              let url = resolveExistingFileURL(rootPath: rootPath, relativePath: relativePath),
              let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        let offset = UInt64(blockIndex) * UInt64(blockSize)
        do {
            try handle.seek(toOffset: offset)
            return try handle.read(upToCount: blockSize)
        } catch {
            return nil
        }
    }

    /// Vrai si le fichier local n'existe pas ou s'il est plus ancien que la version distante.
    static func isRemoteNewer(at rootPath: String, relativePath: String, remoteMtimeMs: Int64) -> Bool {
        guard let url = resolveExistingFileURL(rootPath: rootPath, relativePath: relativePath),
              let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else {
            return true
        }
        return remoteMtimeMs > Int64(date.timeIntervalSince1970 * 1000)
    }

    static func ensureDirectory(at rootPath: String, relativePath: String) {
        guard isSafeRelativePath(relativePath) else { return }
        let dirURL = URL(fileURLWithPath: rootPath).appendingPathComponent(relativePath)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
    }

    static func backupVersionIfNeeded(at rootPath: String, relativePath: String, keepVersions: Bool) {
        guard keepVersions, isSafeRelativePath(relativePath) else { return }
        let fm = FileManager.default
        let source = URL(fileURLWithPath: rootPath).appendingPathComponent(relativePath)
        guard fm.fileExists(atPath: source.path) else { return }

        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let versionsDir = URL(fileURLWithPath: rootPath).appendingPathComponent(".msynch-versions", isDirectory: true)
        let dest = versionsDir.appendingPathComponent("\(relativePath).\(stamp)")
        try? fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.copyItem(at: source, to: dest)
    }

    static func writeFileAtomically(
        at rootPath: String,
        relativePath: String,
        data: Data,
        mtimeMs: Int64,
        keepVersions: Bool
    ) throws {
        guard isSafeRelativePath(relativePath) else {
            throw NSError(domain: "mSYNCH.FolderIndexer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid relative path"])
        }
        let fm = FileManager.default
        let targetURL = URL(fileURLWithPath: rootPath).appendingPathComponent(relativePath)
        try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        backupVersionIfNeeded(at: rootPath, relativePath: relativePath, keepVersions: keepVersions)

        let tmpURL = targetURL.deletingLastPathComponent()
            .appendingPathComponent(".\(targetURL.lastPathComponent).msynch.tmp")
        try data.write(to: tmpURL, options: .atomic)

        let modDate = Date(timeIntervalSince1970: TimeInterval(mtimeMs) / 1000.0)
        try? fm.setAttributes([.modificationDate: modDate], ofItemAtPath: tmpURL.path)

        if fm.fileExists(atPath: targetURL.path) {
            _ = try fm.replaceItemAt(targetURL, withItemAt: tmpURL)
        } else {
            try fm.moveItem(at: tmpURL, to: targetURL)
        }
    }

    static func conflictFilePath(relativePath: String, remoteDeviceName: String, date: Date = Date()) -> String {
        let ns = relativePath as NSString
        let ext = ns.pathExtension
        let stem = ns.deletingPathExtension
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmmss"
        let safePeer = remoteDeviceName.replacingOccurrences(of: " ", with: "_")
        if ext.isEmpty {
            return "\(stem).sync-conflict-\(df.string(from: date))-\(safePeer)"
        }
        return "\(stem).sync-conflict-\(df.string(from: date))-\(safePeer).\(ext)"
    }
}
