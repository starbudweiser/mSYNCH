import AppKit

extension NSStatusItem {
    /// Ouvre le menu contextuel sous l'icône sur son écran (règle Socle multi-écrans, jamais `statusItem.menu`).
    func socleShow(_ menu: NSMenu) {
        guard let button = self.button else { return }
        let mouse = NSEvent.mouseLocation
        var anchor: NSPoint

        if let win = button.window {
            let rect = win.convertToScreen(button.convert(button.bounds, to: nil))
            let dist = hypot(rect.midX - mouse.x, rect.midY - mouse.y)
            if dist > 1000 {
                anchor = NSPoint(x: mouse.x, y: mouse.y - 6)
            } else {
                anchor = NSPoint(x: rect.minX, y: rect.minY - 4)
            }
        } else {
            anchor = NSPoint(x: mouse.x, y: mouse.y - 6)
        }
        menu.popUp(positioning: nil, at: anchor, in: nil)
    }
}

@MainActor
final class PresenceController: NSObject {
    private var statusItem: NSStatusItem?
    private unowned let engine: SyncEngine
    private let onOpenWindow: () -> Void
    private let onOpenPairing: () -> Void
    private let onOpenSettings: () -> Void
    private let onOpenAbout: () -> Void

    init(
        engine: SyncEngine,
        onOpenWindow: @escaping () -> Void,
        onOpenPairing: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onOpenAbout: @escaping () -> Void
    ) {
        self.engine = engine
        self.onOpenWindow = onOpenWindow
        self.onOpenPairing = onOpenPairing
        self.onOpenSettings = onOpenSettings
        self.onOpenAbout = onOpenAbout
        super.init()
        applyPresence(engine.settings.presence)
    }

    func applyPresence(_ mode: PresenceMode) {
        switch mode {
        case .dock:
            NSApp.setActivationPolicy(.regular)
            removeStatusItem()
        case .menubar:
            NSApp.setActivationPolicy(.accessory)
            ensureStatusItem()
        case .both:
            NSApp.setActivationPolicy(.regular)
            ensureStatusItem()
        }
    }

    private func ensureStatusItem() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = item.button {
            btn.image = Self.coloredMenuIcon()
            btn.target = self
            btn.action = #selector(handleStatusClick(_:))
            btn.sendAction(on: [.leftMouseUp, .rightMouseUp])
            btn.toolTip = "mSYNCH"
        }
        self.statusItem = item
    }

    private func removeStatusItem() {
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    @objc private func handleStatusClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            onOpenWindow()
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            let menu = buildMenu()
            statusItem?.socleShow(menu)
        } else {
            onOpenWindow()
        }
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        // Règle Socle : pas de lettre colorée dans les menus déroulants
        let openItem = NSMenuItem(title: L10n.t("menu.open"), action: #selector(actOpen), keyEquivalent: "o")
        openItem.target = self
        menu.addItem(openItem)
        menu.addItem(.separator())

        if !engine.peers.isEmpty {
            for p in engine.peers {
                let state = p.isOnline ? L10n.t("device.online") : L10n.t("device.offline")
                let item = NSMenuItem(title: "\(p.name) — \(state)", action: nil, keyEquivalent: "")
                item.isEnabled = false
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }

        let scanItem = NSMenuItem(title: L10n.t("menu.scan_all"), action: #selector(actScan), keyEquivalent: "r")
        scanItem.target = self
        menu.addItem(scanItem)

        let pauseTitle = engine.isAllPaused ? L10n.t("menu.resume_all") : L10n.t("menu.pause_all")
        let pauseItem = NSMenuItem(title: pauseTitle, action: #selector(actPause), keyEquivalent: "")
        pauseItem.target = self
        menu.addItem(pauseItem)

        let pairItem = NSMenuItem(title: L10n.t("menu.pair"), action: #selector(actPair), keyEquivalent: "")
        pairItem.target = self
        menu.addItem(pairItem)
        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: L10n.t("menu.settings"), action: #selector(actSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let aboutItem = NSMenuItem(title: L10n.t("menu.about"), action: #selector(actAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        let quitItem = NSMenuItem(title: L10n.t("menu.quit"), action: #selector(actQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func actOpen() { onOpenWindow() }
    @objc private func actScan() { engine.scanAllFolders() }
    @objc private func actPause() { engine.togglePauseAll() }
    @objc private func actPair() { onOpenWindow(); onOpenPairing() }
    @objc private func actSettings() { onOpenWindow(); onOpenSettings() }
    @objc private func actAbout() { onOpenAbout() }
    @objc private func actQuit() { NSApp.terminate(nil) }

    /// Silhouette en couleur sans carré de fond (18x18 pt, @2x net) — choix validé par Stéphan.
    static func coloredMenuIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let cx = rect.midX
            let cy = rect.midY
            let r: CGFloat = 6.2

            ctx.setStrokeColor(NSColor(srgbRed: 0.18, green: 0.80, blue: 0.82, alpha: 1.0).cgColor)
            ctx.setFillColor(NSColor(srgbRed: 0.18, green: 0.80, blue: 0.82, alpha: 1.0).cgColor)
            ctx.setLineWidth(2.1)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            func arc(_ s: CGFloat, _ e: CGFloat) {
                let p = CGMutablePath()
                p.addArc(center: CGPoint(x: cx, y: cy), radius: r, startAngle: s, endAngle: e, clockwise: false)
                ctx.addPath(p)
                ctx.strokePath()

                let tx = cx + r * cos(e)
                let ty = cy + r * sin(e)
                let tan = e + .pi / 2.0
                let al: CGFloat = 3.2
                let sp: CGFloat = 0.72
                let a = CGMutablePath()
                a.move(to: CGPoint(x: tx - al * cos(tan - sp), y: ty - al * sin(tan - sp)))
                a.addLine(to: CGPoint(x: tx + 0.5 * cos(tan), y: ty + 0.5 * sin(tan)))
                a.addLine(to: CGPoint(x: tx - al * cos(tan + sp), y: ty - al * sin(tan + sp)))
                ctx.setLineWidth(1.8)
                ctx.addPath(a)
                ctx.strokePath()
                ctx.setLineWidth(2.1)
            }

            arc(0.28 * .pi, 1.02 * .pi)
            arc(1.28 * .pi, 2.02 * .pi)
            ctx.fillEllipse(in: CGRect(x: cx - 1.5, y: cy - 1.5, width: 3.0, height: 3.0))
            return true
        }
        img.isTemplate = false
        return img
    }
}
