import AppKit
import Foundation

enum VersionCompare {
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = parse(candidate)
        let b = parse(current)
        let count = max(a.count, b.count)
        for i in 0..<count {
            let va = i < a.count ? a[i] : 0
            let vb = i < b.count ? b[i] : 0
            if va != vb { return va > vb }
        }
        return false
    }

    private static func parse(_ s: String) -> [Int] {
        s.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            .split(separator: ".")
            .compactMap { Int($0) }
    }
}

@MainActor
final class Updater: ObservableObject {
    @Published var statusText: String = ""
    @Published var isChecking: Bool = false
    @Published var isDownloading: Bool = false
    @Published var availableVersion: String? = nil
    @Published var downloadURL: URL? = nil

    private let repo = "starbudweiser/mSYNCH"
    private let teamID = "35KLMK53PN"
    private let checkInterval: TimeInterval = 24 * 3600
    private var dailyTimer: Timer?

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private var isDevBuild: Bool {
        Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true
    }

    func startDailyTimer(isBusy: @escaping () -> Bool, autoUpdate: @escaping () -> Bool) {
        guard !isDevBuild else { return }
        dailyTimer?.invalidate()

        // Vérification initiale si > 24 h depuis la dernière
        if autoUpdate() {
            let last = UserDefaults.standard.object(forKey: "msynch.updateLastCheck") as? Date ?? .distantPast
            if Date().timeIntervalSince(last) >= checkInterval {
                checkNow(autoInstallIfAvailable: true, isBusy: isBusy)
            }
        }

        // Vérification périodique toutes les heures (déclenche le check si > 24 h ou installe quand inactif)
        dailyTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, autoUpdate() else { return }
                if self.availableVersion != nil, !isBusy() {
                    self.installNow(isBusy: isBusy())
                    return
                }
                let last = UserDefaults.standard.object(forKey: "msynch.updateLastCheck") as? Date ?? .distantPast
                if Date().timeIntervalSince(last) >= self.checkInterval {
                    self.checkNow(autoInstallIfAvailable: true, isBusy: isBusy)
                }
            }
        }
    }

    func checkNow(autoInstallIfAvailable: Bool = false, isBusy: (() -> Bool)? = nil) {
        guard !isChecking, !isDownloading else { return }
        isChecking = true
        statusText = L10n.t("upd.checking")

        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            isChecking = false
            statusText = L10n.t("upd.error")
            return
        }

        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15

        Task {
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                      let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = json["tag_name"] as? String else {
                    self.availableVersion = nil
                    self.downloadURL = nil
                    self.statusText = L10n.t("upd.uptodate", self.currentVersion)
                    self.isChecking = false
                    return
                }
                UserDefaults.standard.set(Date(), forKey: "msynch.updateLastCheck")
                let latest = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
                if VersionCompare.isNewer(latest, than: self.currentVersion) {
                    let assets = json["assets"] as? [[String: Any]] ?? []
                    if let zip = assets.first(where: { ($0["name"] as? String)?.hasSuffix(".zip") == true }),
                       let dl = zip["browser_download_url"] as? String,
                       let dlURL = URL(string: dl) {
                        self.availableVersion = latest
                        self.downloadURL = dlURL
                        self.statusText = L10n.t("upd.available", latest)
                        self.isChecking = false
                        if autoInstallIfAvailable, !(isBusy?() ?? false), !self.isDevBuild {
                            self.installNow(isBusy: false)
                        }
                        return
                    }
                }
                self.availableVersion = nil
                self.downloadURL = nil
                self.statusText = L10n.t("upd.uptodate", self.currentVersion)
            } catch {
                self.statusText = L10n.t("upd.error")
            }
            self.isChecking = false
        }
    }

    func installNow(isBusy: Bool) {
        guard !isBusy, !isDownloading, !isDevBuild, let url = downloadURL else { return }
        isDownloading = true
        statusText = L10n.t("upd.downloading")

        Task {
            do {
                let work = FileManager.default.temporaryDirectory
                    .appendingPathComponent("mSYNCH-update-\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

                let (tmp, resp) = try await URLSession.shared.download(from: url)
                guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
                    throw UpdateError.download
                }

                let zipURL = work.appendingPathComponent("mSYNCH.zip")
                try FileManager.default.moveItem(at: tmp, to: zipURL)

                let extractDir = work.appendingPathComponent("out")
                try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
                let unzipOK = await runProcess("/usr/bin/ditto", ["-x", "-k", zipURL.path, extractDir.path]).status == 0
                guard unzipOK else { throw UpdateError.download }

                let appURL = extractDir.appendingPathComponent("mSYNCH.app")
                guard FileManager.default.fileExists(atPath: appURL.path) else {
                    throw UpdateError.download
                }

                try await verifyApp(appURL)
                try swapAndRelaunch(newApp: appURL, workDir: work)
            } catch let err as UpdateError {
                self.statusText = err.localizedDescription
                self.isDownloading = false
            } catch {
                self.statusText = L10n.t("upd.err.download")
                self.isDownloading = false
            }
        }
    }

    private func verifyApp(_ app: URL) async throws {
        let strict = await runProcess("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        guard strict.status == 0 else { throw UpdateError.badSignature }

        let info = await runProcess("/usr/bin/codesign", ["-dv", "--verbose=2", app.path])
        let combined = info.stdout + info.stderr
        guard combined.contains("TeamIdentifier=\(teamID)") else {
            throw UpdateError.badSignature
        }

        guard let plist = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              plist["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              let v = plist["CFBundleShortVersionString"] as? String,
              VersionCompare.isNewer(v, than: currentVersion) else {
            throw UpdateError.badVersion
        }
    }

    private func swapAndRelaunch(newApp: URL, workDir: URL) throws {
        let target = Bundle.main.bundlePath
        let script = workDir.appendingPathComponent("swap.sh")
        let body = """
        #!/bin/sh
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.3; done
        rm -rf "\(target)" && /usr/bin/ditto "\(newApp.path)" "\(target)" && /usr/bin/open -g "\(target)"
        rm -rf "\(workDir.path)"
        """
        try body.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = [script.path]
        try p.run()
        NSApp.terminate(nil)
    }

    private func runProcess(_ executable: String, _ arguments: [String]) async -> (status: Int32, stdout: String, stderr: String) {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: executable)
                p.arguments = arguments
                let outPipe = Pipe()
                let errPipe = Pipe()
                p.standardOutput = outPipe
                p.standardError = errPipe
                do {
                    try p.run()
                    p.waitUntilExit()
                    let out = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    cont.resume(returning: (p.terminationStatus, out, err))
                } catch {
                    cont.resume(returning: (-1, "", error.localizedDescription))
                }
            }
        }
    }

    enum UpdateError: LocalizedError {
        case download, badSignature, badVersion
        var errorDescription: String? {
            switch self {
            case .download: return L10n.t("upd.err.download")
            case .badSignature: return L10n.t("upd.err.signature")
            case .badVersion: return L10n.t("upd.err.version")
            }
        }
    }
}
