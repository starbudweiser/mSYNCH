import CryptoKit
import Foundation

enum FolderIndexer {
    static let blockSize = 128 * 1024 // 128 KiB (identique sur Android)

    static func scanFolder(at rootPath: String, ignoreRaw: String, previous: [FileIndexEntry] = []) -> [FileIndexEntry] {
        let fm = FileManager.default
        let rootURL = URL(fileURLWithPath: rootPath).standardizedFileURL
        guard fm.fileExists(atPath: rootURL.path) else { return [] }

        let rules = IgnoreRules(raw: ignoreRaw)
        let prevMap = Dictionary(uniqueKeysWithValues: previous.map { ($0.relativePath, $0) })
        var entries: [FileIndexEntry] = []

        guard let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsPackageDescendants]
        ) else { return [] }

        let rootPrefix = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"

        for case let fileURL as URL in enumerator {
            let stdPath = fileURL.standardizedFileURL.path
            guard stdPath.hasPrefix(rootPrefix) else { continue }
            let relPath = String(stdPath.dropFirst(rootPrefix.count))

            if rules.shouldIgnore(relativePath: relPath) {
                if (try? fileURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    enumerator.skipDescendants()
                }
                continue
            }

            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
                  values.isRegularFile == true else {
                continue
            }

            let size = Int64(values.fileSize ?? 0)
            let mtimeMs = Int64((values.contentModificationDate?.timeIntervalSince1970 ?? 0) * 1000)

            if let cached = prevMap[relPath], cached.size == size, cached.mtimeMs == mtimeMs, !cached.deleted {
                entries.append(cached)
            } else if let (fileHash, blockHashes) = hashFile(at: fileURL) {
                entries.append(FileIndexEntry(
                    relativePath: relPath,
                    size: size,
                    mtimeMs: mtimeMs,
                    deleted: false,
                    sha256: fileHash,
                    blockHashes: blockHashes
                ))
            }
        }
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

    static func readBlock(at rootPath: String, relativePath: String, blockIndex: Int) -> Data? {
        let url = URL(fileURLWithPath: rootPath).appendingPathComponent(relativePath)
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        let offset = UInt64(blockIndex) * UInt64(blockSize)
        do {
            try handle.seek(toOffset: offset)
            return try handle.read(upToCount: blockSize)
        } catch {
            return nil
        }
    }

    static func backupVersionIfNeeded(at rootPath: String, relativePath: String, keepVersions: Bool) {
        guard keepVersions else { return }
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
        let url = URL(fileURLWithPath: relativePath)
        let ext = url.pathExtension
        let stem = url.deletingPathExtension().path
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmmss"
        let safePeer = remoteDeviceName.replacingOccurrences(of: " ", with: "_")
        if ext.isEmpty {
            return "\(stem).sync-conflict-\(df.string(from: date))-\(safePeer)"
        }
        return "\(stem).sync-conflict-\(df.string(from: date))-\(safePeer).\(ext)"
    }
}
