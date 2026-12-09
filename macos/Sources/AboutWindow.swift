import AppKit
import SwiftUI

@MainActor
final class AboutWindowController {
    static let shared = AboutWindowController()
    private var window: NSWindow?

    func show(relativeTo hostWindow: NSWindow?) {
        if let w = window {
            centerWindow(w, relativeTo: hostWindow)
            w.makeKeyAndOrderFront(nil)
            return
        }

        let hosting = NSHostingController(rootView: AboutContentView())
        let win = NSWindow(contentViewController: hosting)
        win.title = L10n.t("about.title")
        win.styleMask = [.titled, .closable, .fullSizeContentView]
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.backgroundColor = Theme.bgNS
        win.isReleasedWhenClosed = false
        win.setContentSize(NSSize(width: 356, height: 420))
        centerWindow(win, relativeTo: hostWindow)
        win.makeKeyAndOrderFront(nil)
        self.window = win
    }

    private func centerWindow(_ win: NSWindow, relativeTo host: NSWindow?) {
        if let host, host.isVisible {
            let hf = host.frame
            let wf = win.frame
            let x = hf.midX - wf.width / 2
            let y = hf.midY - wf.height / 2
            win.setFrameOrigin(NSPoint(x: x, y: y))
        } else if let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main {
            let vf = screen.visibleFrame
            let wf = win.frame
            win.setFrameOrigin(NSPoint(x: vf.midX - wf.width / 2, y: vf.midY - wf.height / 2))
        }
    }
}

private struct AboutContentView: View {
    private var versionString: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "Version \(v) (\(b))"
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 84, height: 84)

            VStack(spacing: 6) {
                BrandWordmark(fontSize: 18)
                Text(versionString)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textMuted)
            }

            Text(L10n.t("about.description"))
                .font(.system(size: 12))
                .foregroundColor(Theme.text)
                .multilineTextAlignment(.center)
                .padding(.top, 6)

            Text("Starbudweiser & Gemini (Google)")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Theme.textStrong)

            Text(L10n.t("about.license"))
                .font(.system(size: 12))
                .foregroundColor(Theme.text)

            VStack(spacing: 4) {
                Text(L10n.t("about.warranty"))
                Text(L10n.t("about.origin"))
                Text(L10n.t("about.collection"))
            }
            .font(.system(size: 11.5))
            .foregroundColor(Theme.textMuted)
            .multilineTextAlignment(.center)

            Button {
                if let url = URL(string: "https://github.com/sponsors/starbudweiser") {
                    NSWorkspace.shared.open(url)
                }
            } label: {
                Text(L10n.t("about.support"))
                    .font(.system(size: 12))
                    .underline()
                    .foregroundColor(Theme.text)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(width: 300)
        .padding(28)
        .background(Theme.bg)
    }
}
