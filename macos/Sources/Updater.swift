import Foundation

@MainActor
final class Updater: ObservableObject {
    @Published var statusText: String = ""
    @Published var isChecking: Bool = false
    @Published var availableVersion: String? = nil
    @Published var downloadURL: URL? = nil

    private let repo = "starbudweiser/mSYNCH"

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    func checkNow() {
        guard !isChecking else { return }
        isChecking = true
        statusText = L10n.t("upd.checking")

        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            isChecking = false
            statusText = L10n.t("upd.error")
            return
        }

        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 12

        Task {
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                      let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = json["tag_name"] as? String else {
                    self.statusText = L10n.t("upd.uptodate", self.currentVersion)
                    self.isChecking = false
                    return
                }
                let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                if latest.compare(self.currentVersion, options: .numeric) == .orderedDescending {
                    self.availableVersion = latest
                    self.statusText = L10n.t("upd.available", latest)
                    if let assets = json["assets"] as? [[String: Any]],
                       let zip = assets.first(where: { ($0["name"] as? String)?.hasSuffix(".zip") == true }),
                       let dl = zip["browser_download_url"] as? String {
                        self.downloadURL = URL(string: dl)
                    }
                } else {
                    self.availableVersion = nil
                    self.statusText = L10n.t("upd.uptodate", self.currentVersion)
                }
            } catch {
                self.statusText = L10n.t("upd.error")
            }
            self.isChecking = false
        }
    }
}
