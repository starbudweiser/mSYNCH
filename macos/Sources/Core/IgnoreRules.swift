import Foundation

struct IgnoreRules {
    private let patterns: [String]

    static let defaultPatterns = ".DS_Store, *.tmp, .Trash, .msynch-versions, *.msynch.tmp, Thumbs.db"

    init(raw: String) {
        var list = raw
            .split { $0 == "," || $0 == "\n" }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        // Always ignore internal temp/version/macOS metadata files
        for mandatory in [".msynch-versions", "*.msynch.tmp", ".DS_Store", "._*", "Icon\r"] {
            if !list.contains(mandatory) { list.append(mandatory) }
        }
        self.patterns = list
    }

    func shouldIgnore(relativePath: String) -> Bool {
        let components = relativePath.split(separator: "/").map(String.init)
        for pattern in patterns {
            for comp in components {
                if Self.globMatch(pattern: pattern, text: comp) {
                    return true
                }
            }
            if Self.globMatch(pattern: pattern, text: relativePath) {
                return true
            }
        }
        return false
    }

    static func globMatch(pattern: String, text: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: pattern)
            .replacingOccurrences(of: "\\*", with: ".*")
            .replacingOccurrences(of: "\\?", with: ".")
        let regexStr = "^\(escaped)$"
        return text.range(of: regexStr, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
