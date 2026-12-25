import AppKit
import SwiftUI

struct PairingSheet: View {
    @ObservedObject var engine: SyncEngine
    @Environment(\.dismiss) private var dismiss

    @State private var remoteId: String = ""
    @State private var remoteName: String = "Huion X50"
    @State private var remoteHost: String = ""
    @State private var copied: Bool = false
    @State private var token: String? = nil

    private var uri: String {
        engine.identity.pairingURI(deviceName: engine.settings.deviceName, port: engine.settings.port, token: token)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.t("pair.title"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(Theme.textStrong)
                Text(L10n.t("pair.sub"))
                    .font(.system(size: 12.5))
                    .foregroundColor(Theme.textMuted)
            }

            HStack(spacing: 18) {
                if let qr = DeviceIdentity.generateQRCode(from: uri, size: 140) {
                    Image(nsImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 136, height: 136)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
                }

                VStack(alignment: .leading, spacing: 8) {
                    PastelPill(
                        text: L10n.t("pair.listening", engine.settings.port),
                        bg: Theme.mintBg,
                        fg: Theme.mintFg,
                        showDot: true
                    )
                    Text(engine.settings.deviceName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Theme.textStrong)
                    Text(engine.identity.deviceId)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundColor(Theme.accentText)
                    if let ip = DeviceIdentity.localIPv4Address() {
                        Text("\(ip):\(engine.settings.port)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundColor(Theme.textMuted)
                    }
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(engine.identity.deviceId, forType: .string)
                        copied = true
                    } label: {
                        Text(copied ? L10n.t("pair.copied") : L10n.t("pair.copy_id"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(Theme.text)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.control))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.float))

            VStack(spacing: 10) {
                HStack {
                    Text(L10n.t("pair.remote_id"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Theme.text)
                    Spacer()
                    TextField("MSYN-XXXX-XXXX-XXXX", text: $remoteId)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .padding(.horizontal, 12)
                        .frame(width: 260, height: 30)
                        .background(Capsule().fill(Theme.card))
                }
                HStack {
                    Text(L10n.t("pair.remote_name"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Theme.text)
                    Spacer()
                    TextField("Huion X50", text: $remoteName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .padding(.horizontal, 12)
                        .frame(width: 260, height: 30)
                        .background(Capsule().fill(Theme.card))
                }
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("pair.remote_host"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(Theme.text)
                        Text(L10n.t("pair.remote_host_desc"))
                            .font(.system(size: 11))
                            .foregroundColor(Theme.textMuted)
                    }
                    Spacer()
                    TextField("192.168.1.42", text: $remoteHost)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .padding(.horizontal, 12)
                        .frame(width: 260, height: 30)
                        .background(Capsule().fill(Theme.card))
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.float))

            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Text(L10n.t("pair.cancel"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Theme.text)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.control))
                }
                .buttonStyle(.plain)

                Button {
                    let parsed = DeviceIdentity.parsePairingURI(remoteId)
                    let finalId = parsed?.deviceId ?? remoteId
                    let finalName = parsed?.name ?? remoteName
                    let finalHost = parsed?.host ?? (remoteHost.isEmpty ? nil : remoteHost)
                    let finalPort = parsed?.port ?? engine.settings.port
                    engine.pairDevice(
                        id: finalId,
                        name: finalName,
                        fingerprint: parsed?.fingerprint ?? "",
                        host: finalHost,
                        port: finalPort,
                        token: parsed?.token
                    )
                    dismiss()
                } label: {
                    Text(L10n.t("pair.confirm"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(Theme.onAccent)
                        .padding(.horizontal, 16)
                        .frame(height: 32)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.accent))
                }
                .buttonStyle(.plain)
                .disabled(remoteId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 640)
        // Le jeton du QR code ne vaut que tant que la feuille est ouverte.
        .onAppear { token = engine.beginPairing() }
        .onDisappear { engine.endPairing() }
    }
}

struct FolderSheet: View {
    @ObservedObject var engine: SyncEngine
    let existing: SyncFolder?
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var localPath: String = ""
    @State private var mode: SyncMode = .bidirectional
    @State private var selectedPeers: Set<String> = []
    @State private var ignorePatterns: String = IgnoreRules.defaultPatterns
    @State private var keepVersions: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(existing == nil ? L10n.t("sheet.folder.add_title") : L10n.t("sheet.folder.edit_title"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(Theme.textStrong)
                Text(L10n.t("sheet.folder.sub"))
                    .font(.system(size: 12.5))
                    .foregroundColor(Theme.textMuted)
            }

            VStack(spacing: 12) {
                HStack {
                    Text(L10n.t("sheet.folder.name"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Theme.text)
                    Spacer()
                    TextField(L10n.currentLanguage.resolvedCode == "fr" ? "Croquis Krita" : "Krita sketches", text: $name)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .padding(.horizontal, 12)
                        .frame(width: 300, height: 30)
                        .background(Capsule().fill(Theme.card))
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("sheet.folder.path"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(Theme.text)
                        Text(L10n.t("sheet.folder.path_desc"))
                            .font(.system(size: 11))
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundColor(Theme.textMuted)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        TextField("/Users/…", text: $localPath)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5, design: .monospaced))
                            .padding(.horizontal, 12)
                            .frame(width: 220, height: 30)
                            .background(Capsule().fill(Theme.card))
                        Button {
                            let panel = NSOpenPanel()
                            panel.canChooseDirectories = true
                            panel.canChooseFiles = false
                            panel.canCreateDirectories = true
                            if panel.runModal() == .OK, let url = panel.url {
                                localPath = url.path
                                if name.isEmpty { name = url.lastPathComponent }
                            }
                        } label: {
                            Text(L10n.t("sheet.folder.choose"))
                                .font(.system(size: 11.5, weight: .medium))
                                .fixedSize()
                                .foregroundColor(Theme.text)
                                .padding(.horizontal, 10)
                                .frame(height: 30)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.control))
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack {
                    Text(L10n.t("sheet.folder.mode"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Theme.text)
                    Spacer()
                    HStack(spacing: 4) {
                        ForEach(SyncMode.allCases) { m in
                            let on = mode == m
                            Button { mode = m } label: {
                                Text(m.label)
                                    .font(.system(size: 11.5, weight: on ? .semibold : .regular))
                                    .foregroundColor(on ? Theme.onAccent : Theme.textMuted)
                                    .padding(.horizontal, 10)
                                    .frame(height: 26)
                                    .background(Capsule().fill(on ? Theme.accent : Theme.card))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if !engine.peers.isEmpty {
                    HStack {
                        Text(L10n.t("sheet.folder.peers"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(Theme.text)
                        Spacer()
                        HStack(spacing: 6) {
                            ForEach(engine.peers) { peer in
                                let on = selectedPeers.contains(peer.id)
                                Button {
                                    if on { selectedPeers.remove(peer.id) } else { selectedPeers.insert(peer.id) }
                                } label: {
                                    PastelPill(
                                        text: (on ? "✓ " : "") + peer.name,
                                        bg: on ? Theme.cyanBg : Theme.control,
                                        fg: on ? Theme.cyanFg : Theme.textMuted
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                HStack {
                    Text(L10n.t("sheet.folder.ignore"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Theme.text)
                    Spacer()
                    TextField(IgnoreRules.defaultPatterns, text: $ignorePatterns)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, design: .monospaced))
                        .padding(.horizontal, 12)
                        .frame(width: 300, height: 30)
                        .background(Capsule().fill(Theme.card))
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("sheet.folder.versions"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(Theme.text)
                        Text(L10n.t("sheet.folder.versions_desc"))
                            .font(.system(size: 11))
                            .foregroundColor(Theme.textMuted)
                    }
                    Spacer()
                    Toggle("", isOn: $keepVersions).labelsHidden().toggleStyle(.switch).tint(Theme.accent)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.float))

            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Text(L10n.t("pair.cancel"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Theme.text)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.control))
                }
                .buttonStyle(.plain)

                Button {
                    let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let cleanPath = localPath.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cleanName.isEmpty, !cleanPath.isEmpty else { return }

                    if var ed = existing {
                        ed.name = cleanName
                        ed.localPath = cleanPath
                        ed.mode = mode
                        ed.peerIds = Array(selectedPeers)
                        ed.ignorePatterns = ignorePatterns
                        ed.keepVersions = keepVersions
                        engine.updateFolder(ed)
                    } else {
                        let f = SyncFolder(
                            id: "msyn-" + UUID().uuidString.prefix(8).lowercased(),
                            name: cleanName,
                            localPath: cleanPath,
                            mode: mode,
                            peerIds: Array(selectedPeers),
                            ignorePatterns: ignorePatterns,
                            keepVersions: keepVersions,
                            paused: false
                        )
                        engine.addFolder(f)
                    }
                    dismiss()
                } label: {
                    Text(existing == nil ? L10n.t("sheet.folder.create") : L10n.t("sheet.folder.save"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(Theme.onAccent)
                        .padding(.horizontal, 16)
                        .frame(height: 32)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.accent))
                }
                .buttonStyle(.plain)
                .disabled(name.isEmpty || localPath.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 640)
        .onAppear {
            if let ex = existing {
                name = ex.name
                localPath = ex.localPath
                mode = ex.mode
                selectedPeers = Set(ex.peerIds)
                ignorePatterns = ex.ignorePatterns
                keepVersions = ex.keepVersions
            } else {
                selectedPeers = Set(engine.peers.map(\.id))
            }
        }
    }
}

struct SettingsSheet: View {
    @ObservedObject var engine: SyncEngine
    @ObservedObject var updater: Updater
    var onOpenAbout: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var draft: AppSettings = AppSettings()
    @State private var portStr: String = "22840"

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L10n.t("settings.title"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(Theme.textStrong)
                Spacer()
                Button(L10n.t("settings.tab.about")) {
                    dismiss()
                    onOpenAbout()
                }
                .buttonStyle(.plain)
                .foregroundColor(Theme.accentText)
            }

            VStack(spacing: 12) {
                HStack {
                    Text(L10n.t("settings.appearance"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Theme.text)
                    Spacer()
                    HStack(spacing: 4) {
                        ForEach(AppearancePref.allCases) { pref in
                            let on = draft.appearance == pref
                            Button {
                                draft.appearance = pref
                                engine.applySettings(draft)
                            } label: {
                                Text(L10n.t("settings.appearance.\(pref.rawValue)"))
                                    .font(.system(size: 11.5, weight: on ? .semibold : .regular))
                                    .foregroundColor(on ? Theme.onAccent : Theme.textMuted)
                                    .padding(.horizontal, 11)
                                    .frame(height: 26)
                                    .background(Capsule().fill(on ? Theme.accent : Theme.card))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack {
                    Text(L10n.t("settings.language"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Theme.text)
                    Spacer()
                    Picker("", selection: $draft.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 160)
                }

                HStack {
                    Text(L10n.t("settings.device_name"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Theme.text)
                    Spacer()
                    TextField("", text: $draft.deviceName)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 12)
                        .frame(width: 220, height: 28)
                        .background(Capsule().fill(Theme.card))
                }

                HStack {
                    Text(L10n.t("settings.port"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Theme.text)
                    Spacer()
                    TextField("22840", text: $portStr)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .padding(.horizontal, 12)
                        .frame(width: 110, height: 28)
                        .background(Capsule().fill(Theme.card))
                }

                HStack {
                    Text(L10n.t("settings.bonjour"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(Theme.text)
                    Spacer()
                    Toggle("", isOn: $draft.enableBonjour).labelsHidden().toggleStyle(.switch).tint(Theme.accent)
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("upd.auto"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(Theme.text)
                        Text(L10n.t("upd.auto_desc"))
                            .font(.system(size: 11))
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundColor(Theme.textMuted)
                    }
                    Spacer()
                    Toggle("", isOn: $draft.autoUpdate).labelsHidden().toggleStyle(.switch).tint(Theme.accent)
                }

                HStack(spacing: 8) {
                    Text(updater.statusText.isEmpty ? L10n.t("upd.uptodate", updater.currentVersion) : updater.statusText)
                        .font(.system(size: 11.5))
                        .foregroundColor(Theme.textMuted)
                    Spacer()
                    if let avail = updater.availableVersion, updater.downloadURL != nil {
                        Button {
                            let busy = engine.folders.contains(where: { $0.state == .syncing })
                            updater.installNow(isBusy: busy)
                        } label: {
                            Text(updater.isDownloading ? L10n.t("upd.downloading") : L10n.t("upd.install", avail))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(Theme.onAccent)
                                .padding(.horizontal, 10)
                                .frame(height: 26)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.accent))
                        }
                        .buttonStyle(.plain)
                        .disabled(updater.isDownloading)
                    }
                    Button {
                        updater.checkNow()
                    } label: {
                        Text(L10n.t("upd.check_now"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(Theme.text)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.control))
                    }
                    .buttonStyle(.plain)
                    .disabled(updater.isChecking || updater.isDownloading)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.float))

            HStack {
                Spacer()
                Button {
                    if let p = Int(portStr), p > 1024, p < 65535 {
                        draft.port = p
                    }
                    engine.applySettings(draft)
                    dismiss()
                } label: {
                    Text(L10n.t("sheet.folder.save"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(Theme.onAccent)
                        .padding(.horizontal, 16)
                        .frame(height: 32)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.accent))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(24)
        .frame(width: 560)
        .onAppear {
            draft = engine.settings
            portStr = String(engine.settings.port)
        }
    }
}
