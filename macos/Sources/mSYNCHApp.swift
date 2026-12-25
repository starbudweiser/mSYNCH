import AppKit
import SwiftUI

@main
struct mSYNCHLauncher {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    private var window: NSWindow?
    private var presence: PresenceController?
    private let engine = SyncEngine()
    private let updater = Updater()

    @Published var showPairingSheet = false
    @Published var showFolderSheet = false
    @Published var editingFolder: SyncFolder? = nil
    @Published var showSettingsSheet = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        let isSilent = args.contains("--silent")

        if let themeIdx = args.firstIndex(of: "--theme"), themeIdx + 1 < args.count {
            let th = args[themeIdx + 1].lowercased()
            if th == "light" {
                engine.settings.appearance = .light
            } else if th == "dark" {
                engine.settings.appearance = .dark
            }
        }
        engine.applyAppearance()
        setupMenuBar()
        createMainWindow(silent: isSilent)

        if !isSilent {
            presence = PresenceController(
                engine: engine,
                onOpenWindow: { [weak self] in self?.showMainWindow() },
                onOpenPairing: { [weak self] in self?.showPairingSheet = true },
                onOpenSettings: { [weak self] in self?.showSettingsSheet = true },
                onOpenAbout: { [weak self] in AboutWindowController.shared.show(relativeTo: self?.window) }
            )
            updater.startDailyTimer(
                isBusy: { [weak self] in
                    guard let eng = self?.engine else { return true }
                    return eng.folders.contains(where: { $0.state == .syncing })
                },
                autoUpdate: { [weak self] in
                    self?.engine.settings.autoUpdate ?? false
                }
            )
        }

        if let capIdx = args.firstIndex(of: "--capture"), capIdx + 1 < args.count {
            let outPath = args[capIdx + 1]
            // --screen <devices|activity|conflicts|folder|settings> : écran à capturer
            if let i = args.firstIndex(of: "--screen"), i + 1 < args.count {
                if let section = NavSection(rawValue: args[i + 1]) { engine.selectedNav = section }
                // Les feuilles ne s'attachent pas à une fenêtre masquée : elles sont rendues dans leur propre fenêtre
                if args[i + 1] == "folder" { showSheetWindow(AnyView(FolderSheet(engine: engine, existing: nil).flatRoundSheet())) }
                if args[i + 1] == "settings" { showSheetWindow(AnyView(SettingsSheet(engine: engine, updater: updater, onOpenAbout: {}).flatRoundSheet())) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.captureWindow(to: outPath)
                NSApp.terminate(nil)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return engine.settings.presence == .dock
    }

    private func createMainWindow(silent: Bool) {
        let rootView = RootHostView(
            delegate: self,
            engine: engine,
            updater: updater,
            onOpenAbout: { [weak self] in AboutWindowController.shared.show(relativeTo: self?.window) }
        )

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1160, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "mSYNCH"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.backgroundColor = Theme.bgNS
        win.minSize = NSSize(width: 960, height: 600)
        win.isReleasedWhenClosed = false

        // NSToolbar unifiée vide pour aligner proprement les boutons de fenêtre sur la rangée de 36px
        let toolbar = NSToolbar(identifier: "mSYNCHToolbar")
        toolbar.showsBaselineSeparator = false
        win.toolbar = toolbar
        win.toolbarStyle = .unifiedCompact

        win.contentViewController = NSHostingController(rootView: rootView)
        centerOnPointerScreen(win)
        self.window = win

        if silent {
            win.orderBack(nil)
        } else {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func showSheetWindow(_ view: AnyView) {
        let win = NSWindow(contentViewController: NSHostingController(rootView: view.background(Theme.bg)))
        win.styleMask = [.borderless]
        win.isReleasedWhenClosed = false
        win.orderBack(nil)
        window = win
    }

    private func showMainWindow() {
        guard let win = window else { return }
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func centerOnPointerScreen(_ win: NSWindow) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        guard let vf = screen?.visibleFrame else { return }
        let wf = win.frame
        let x = vf.midX - wf.width / 2
        let y = vf.midY - wf.height / 2
        win.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func setupMenuBar() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)

        let appMenu = NSMenu()
        let about = NSMenuItem(title: L10n.t("menu.about"), action: #selector(menuAbout), keyEquivalent: "")
        about.target = self
        appMenu.addItem(about)
        appMenu.addItem(.separator())

        let settings = NSMenuItem(title: L10n.t("menu.settings"), action: #selector(menuSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())

        let quit = NSMenuItem(title: L10n.t("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenu.addItem(quit)

        appItem.submenu = appMenu
        NSApp.mainMenu = mainMenu
    }

    @objc private func menuAbout() {
        AboutWindowController.shared.show(relativeTo: window)
    }

    @objc private func menuSettings() {
        showSettingsSheet = true
    }

    /// Capture la fenêtre complète avec les boutons de fenêtre (contentView.superview) sans voler le focus.
    private func captureWindow(to path: String) {
        guard let win = window, let frameView = win.styleMask.contains(.titled) ? win.contentView?.superview : win.contentView else { return }
        frameView.layoutSubtreeIfNeeded()
        let bounds = frameView.bounds
        // 2x quel que soit l'écran, pour des captures nettes
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return }
        rep.size = bounds.size
        frameView.cacheDisplay(in: bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? png.write(to: url)
    }
}

private struct RootHostView: View {
    @ObservedObject var delegate: AppDelegate
    @ObservedObject var engine: SyncEngine
    @ObservedObject var updater: Updater
    var onOpenAbout: () -> Void

    var body: some View {
        MainView(
            engine: engine,
            updater: updater,
            showPairingSheet: $delegate.showPairingSheet,
            showFolderSheet: $delegate.showFolderSheet,
            editingFolder: $delegate.editingFolder,
            showSettingsSheet: $delegate.showSettingsSheet,
            onOpenAbout: onOpenAbout
        )
    }
}
