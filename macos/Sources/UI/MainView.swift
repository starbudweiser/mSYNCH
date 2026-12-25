import AppKit
import SwiftUI

struct MainView: View {
    @ObservedObject var engine: SyncEngine
    @ObservedObject var updater: Updater
    @Binding var showPairingSheet: Bool
    @Binding var showFolderSheet: Bool
    @Binding var editingFolder: SyncFolder?
    @Binding var showSettingsSheet: Bool
    var onOpenAbout: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            HStack(spacing: 0) {
                sidebar
                    .frame(width: 300)
                    .padding(8)
                mainArea
                    .padding(.top, 8)
                    .padding(.trailing, 8)
                    .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.bg)
        .ignoresSafeArea(.container, edges: .top)
        .sheet(isPresented: $showPairingSheet) {
            PairingSheet(engine: engine)
                .flatRoundSheet()
        }
        .sheet(isPresented: $showFolderSheet) {
            FolderSheet(engine: engine, existing: editingFolder)
                .flatRoundSheet()
        }
        .sheet(isPresented: $showSettingsSheet) {
            SettingsSheet(engine: engine, updater: updater, onOpenAbout: onOpenAbout)
                .flatRoundSheet()
        }
    }

    // MARK: - Barre de titre compacte 36px alignée sur les boutons de fenêtre

    private var titleBar: some View {
        HStack(spacing: 10) {
            // Espace pour les 3 boutons de fenêtre natifs macOS (règle Socle)
            Color.clear.frame(width: 78, height: 1)

            BrandWordmark(fontSize: 14)

            Spacer()

            if engine.onlinePeersCount > 0 {
                PastelPill(
                    text: L10n.t("bar.online_count", engine.onlinePeersCount),
                    bg: Theme.mintBg,
                    fg: Theme.mintFg,
                    showDot: true
                )
            } else {
                PastelPill(
                    text: L10n.t("bar.no_peer"),
                    bg: Theme.control,
                    fg: Theme.textMuted,
                    showDot: true
                )
            }

            HStack(spacing: 8) {
                Text("↓ \(ByteFormat.rate(engine.downloadRate))")
                    .foregroundColor(Theme.rateDl)
                Text("↑ \(ByteFormat.rate(engine.uploadRate))")
                    .foregroundColor(Theme.rateUl)
            }
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .monospacedDigit()
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Theme.control))

            Button {
                engine.togglePauseAll()
            } label: {
                Text(engine.isAllPaused ? L10n.t("bar.resume_all") : L10n.t("bar.pause_all"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(Theme.text)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.control))
            }
            .buttonStyle(.plain)

            Button {
                showPairingSheet = true
            } label: {
                Text(L10n.t("bar.pair_qr"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(Theme.onAccent)
                    .padding(.horizontal, 11)
                    .frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.accent))
            }
            .buttonStyle(.plain)
        }
        .padding(.trailing, 14)
        .frame(height: 36)
    }

    // MARK: - Colonne latérale 300px

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.t("nav.section").uppercased())
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(Theme.textMuted)
                    .padding(.horizontal, 6)

                navRow(.folders, icon: "arrow.left.arrow.right", title: L10n.t("nav.folders"), badge: engine.folders.count)
                navRow(.devices, icon: "laptopcomputer.and.ipad", title: L10n.t("nav.devices"), badge: engine.peers.count)
                navRow(.activity, icon: "list.bullet", title: L10n.t("nav.activity"), badge: engine.events.count)
                navRow(.conflicts, icon: "exclamationmark.triangle", title: L10n.t("nav.conflicts"), badge: engine.conflicts.count)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.t("side.devices").uppercased())
                    Spacer()
                    Text("LAN")
                }
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(Theme.textMuted)
                .padding(.horizontal, 6)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(Array(engine.peers.enumerated()), id: \.element.id) { idx, peer in
                            sidebarPeerRow(peer, index: idx)
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            // Carte Cet appareil
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(L10n.t("side.this_device")) · \(engine.settings.deviceName)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Theme.textStrong)
                        .lineLimit(1)
                    Spacer()
                    PastelPill(text: L10n.t("side.active"), bg: Theme.mintBg, fg: Theme.mintFg)
                }

                Text("ID : \(engine.identity.deviceId)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(Theme.accentText)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Button {
                        showPairingSheet = true
                    } label: {
                        Text(L10n.t("side.my_qr"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(Theme.text)
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.control))
                    }
                    .buttonStyle(.plain)

                    Button {
                        editingFolder = nil
                        showFolderSheet = true
                    } label: {
                        Text(L10n.t("side.add_folder_short"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(Theme.onAccent)
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.accent))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: Theme.subcardRadius, style: .continuous).fill(Theme.float))
        }
        .padding(12)
        .frame(maxHeight: .infinity)
        .flatRoundSurface(radius: Theme.paneRadius, fill: Theme.side)
    }

    private func navRow(_ section: NavSection, icon: String, title: String, badge: Int) -> some View {
        let isSelected = engine.selectedNav == section
        return Button {
            engine.selectedNav = section
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(isSelected ? Theme.accentText : Theme.textMuted)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(isSelected ? Theme.textStrong : Theme.text)
                    .lineLimit(1)
                Spacer()
                Text("\(badge)")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(isSelected ? Theme.onAccent : Theme.textMuted)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(isSelected ? Theme.accent : Theme.control))
            }
            .padding(.horizontal, 10)
            .frame(height: 33)
            .background(
                RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                    .fill(isSelected ? Theme.surfaceSelected : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }

    private func sidebarPeerRow(_ peer: PeerDevice, index: Int) -> some View {
        let colors = index == 0 ? (Theme.lilacBg, Theme.lilacFg) : Theme.tileColors(index: index - 1)
        return HStack(spacing: 10) {
            Text(peer.monogram)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(colors.1)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(colors.0))

            VStack(alignment: .leading, spacing: 2) {
                Text(peer.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(Theme.textStrong)
                    .lineLimit(1)
                Text(peer.currentHost ?? (peer.isOnline ? L10n.t("device.lan") : L10n.t("device.offline")))
                    .font(.system(size: 11))
                    .foregroundColor(Theme.textMuted)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if peer.isOnline && peer.syncProgress < 0.99 {
                PastelPill(text: "\(Int(peer.syncProgress * 100)) %", bg: Theme.cyanBg, fg: Theme.cyanFg)
            } else if peer.isOnline {
                PastelPill(text: L10n.t("device.uptodate"), bg: Theme.mintBg, fg: Theme.mintFg)
            } else {
                PastelPill(text: L10n.t("device.offline"), bg: Theme.control, fg: Theme.textMuted)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Theme.subcardRadius, style: .continuous).fill(Theme.float))
    }

    // MARK: - Zone principale

    private var mainArea: some View {
        Group {
            switch engine.selectedNav {
            case .folders:
                foldersScreen
            case .devices:
                devicesScreen
            case .activity:
                activityScreen
            case .conflicts:
                conflictsScreen
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .flatRoundSurface(radius: Theme.paneRadius, fill: Theme.main)
    }

    // MARK: - Écran 1 : Dossiers synchronisés

    private var foldersScreen: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("main.folders_title"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(Theme.textStrong)
                    Text(L10n.t("main.folders_sub"))
                        .font(.system(size: 12))
                        .foregroundColor(Theme.textMuted)
                }
                Spacer()
                HStack(spacing: 8) {
                    Button {
                        engine.scanAllFolders()
                    } label: {
                        Text(L10n.t("main.scan_all"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Theme.text)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).fill(Theme.control))
                    }
                    .buttonStyle(.plain)

                    Button {
                        editingFolder = nil
                        showFolderSheet = true
                    } label: {
                        Text(L10n.t("main.add_folder"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Theme.onAccent)
                            .padding(.horizontal, 13)
                            .frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).fill(Theme.accent))
                    }
                    .buttonStyle(.plain)
                }
            }

            // 4 KPI symétriques sur 1 ligne
            HStack(spacing: 10) {
                kpiCard(
                    title: L10n.t("kpi.files"),
                    value: "\(engine.totalFilesCount)",
                    sub: L10n.t("kpi.indexed_size", ByteFormat.string(engine.totalBytesCount)),
                    valueColor: Theme.textStrong
                )
                kpiCard(
                    title: L10n.t("kpi.transfer"),
                    value: ByteFormat.rate(engine.downloadRate),
                    sub: engine.downloadRate > 0 ? L10n.t("device.lan") : L10n.t("kpi.transfer_idle"),
                    valueColor: Theme.accentText
                )
                kpiCard(
                    title: L10n.t("kpi.uptodate"),
                    value: "\(engine.upToDateFoldersCount) / \(engine.folders.count)",
                    sub: L10n.t("kpi.folder_summary", engine.syncingFoldersCount, engine.pausedFoldersCount),
                    valueColor: Theme.okText
                )
                kpiCard(
                    title: L10n.t("kpi.protocol"),
                    value: "v\(WireProtocol.currentVersion)",
                    sub: L10n.t("kpi.protocol_sub", engine.settings.port),
                    valueColor: Theme.textStrong
                )
            }

            // Recherche + 4 filtres symétriques sur 1 ligne
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.textMuted)
                    TextField(L10n.t("main.search_placeholder"), text: $engine.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .foregroundColor(Theme.text)
                }
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(Capsule().fill(Theme.card))
                .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 0.5))

                HStack(spacing: 6) {
                    filterPill(.all, label: L10n.t("filter.all", engine.folders.count))
                    filterPill(.syncing, label: L10n.t("filter.syncing", engine.syncingFoldersCount))
                    filterPill(.upToDate, label: L10n.t("filter.uptodate", engine.upToDateFoldersCount))
                    filterPill(.paused, label: L10n.t("filter.paused", engine.pausedFoldersCount))
                }
            }

            // Liste des dossiers
            if engine.filteredFolders.isEmpty {
                VStack(spacing: 10) {
                    Text(L10n.t("folder.empty"))
                        .font(.system(size: 13))
                        .foregroundColor(Theme.textMuted)
                    Button {
                        editingFolder = nil
                        showFolderSheet = true
                    } label: {
                        Text(L10n.t("main.add_folder"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Theme.onAccent)
                            .padding(.horizontal, 14)
                            .frame(height: 32)
                            .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).fill(Theme.accent))
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 8) {
                        ForEach(Array(engine.filteredFolders.enumerated()), id: \.element.id) { idx, folder in
                            folderRow(folder, index: idx)
                        }
                    }
                }
            }

            // Bandeau d'activité récente
            activityFooter
        }
    }

    private func kpiCard(title: String, value: String, sub: String, valueColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Theme.textMuted)
            Text(value)
                .font(.system(size: 17, weight: .bold))
                .monospacedDigit()
                .foregroundColor(valueColor)
            Text(sub)
                .font(.system(size: 11))
                .foregroundColor(Theme.textMuted)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flatRoundSurface(radius: Theme.subcardRadius, fill: Theme.card)
    }

    private func filterPill(_ filter: FolderFilter, label: String) -> some View {
        let on = engine.folderFilter == filter
        return Button {
            engine.folderFilter = filter
        } label: {
            Text(label)
                .font(.system(size: 11.5, weight: on ? .semibold : .medium))
                .foregroundColor(on ? Theme.onAccent : Theme.textMuted)
                .padding(.horizontal, 11)
                .frame(height: 30)
                .background(Capsule().fill(on ? Theme.accent : Theme.control))
        }
        .buttonStyle(.plain)
    }

    private func folderRow(_ folder: SyncFolder, index: Int) -> some View {
        let isSelected = engine.selectedFolderId == folder.id
        let tile = Theme.tileColors(index: index)

        return HStack(spacing: 12) {
            Text(folder.monogram)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(tile.1)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tile.0))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(folder.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundColor(Theme.textStrong)
                        .lineLimit(1)
                        .help(folder.name)
                    PastelPill(text: folder.mode.label, bg: Theme.control, fg: Theme.textMuted)
                        .fixedSize(horizontal: true, vertical: false)
                }
                Text(folder.localPath)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(Theme.textMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(minWidth: 220, maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(engine.peerNamesSummary(for: folder))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(Theme.text)
                    .lineLimit(1)
                Text(L10n.t("folder.files_count", folder.fileCount, ByteFormat.string(folder.totalBytes)))
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundColor(Theme.textMuted)
                    .lineLimit(1)
            }
            .frame(width: 140, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                if folder.paused {
                    PastelPill(text: L10n.t("folder.state.paused"), bg: Theme.peachBg, fg: Theme.peachFg)
                } else if folder.state == .syncing {
                    PastelPill(text: L10n.t("folder.state.syncing", Int(folder.progress * 100)), bg: Theme.cyanBg, fg: Theme.cyanFg)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.control)
                            Capsule().fill(Theme.accent).frame(width: max(4, geo.size.width * folder.progress))
                        }
                    }
                    .frame(height: 5)
                    if let fn = folder.activeFileName {
                        Text(fn)
                            .font(.system(size: 10.5))
                            .foregroundColor(Theme.textMuted)
                            .lineLimit(1)
                    }
                } else if folder.state == .error {
                    PastelPill(text: L10n.t("folder.state.suspended"), bg: Theme.coralBg, fg: Theme.coralFg)
                } else if folder.state == .scanning {
                    PastelPill(text: L10n.t("folder.state.scanning"), bg: Theme.lavBg, fg: Theme.lavFg)
                } else {
                    PastelPill(text: L10n.t("folder.state.uptodate"), bg: Theme.mintBg, fg: Theme.mintFg)
                }
            }
            .frame(width: 136, alignment: .leading)

            HStack(spacing: 6) {
                Button {
                    if folder.paused {
                        engine.togglePauseFolder(id: folder.id)
                    } else if folder.state == .syncing {
                        engine.togglePauseFolder(id: folder.id)
                    } else {
                        NSWorkspace.shared.open(URL(fileURLWithPath: folder.localPath))
                    }
                } label: {
                    Text(folder.paused ? L10n.t("folder.resume") : (folder.state == .syncing ? L10n.t("folder.pause") : L10n.t("folder.open")))
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundColor(Theme.text)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.control))
                }
                .buttonStyle(.plain)

                Menu {
                    Button(L10n.t("folder.rescan")) { engine.scanFolder(id: folder.id) }
                    Button(folder.paused ? L10n.t("folder.resume") : L10n.t("folder.pause")) {
                        engine.togglePauseFolder(id: folder.id)
                    }
                    Button(L10n.t("folder.edit")) {
                        editingFolder = folder
                        showFolderSheet = true
                    }
                    Divider()
                    Button(L10n.t("folder.remove"), role: .destructive) {
                        engine.removeFolder(id: folder.id)
                    }
                } label: {
                    Text("⋯")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Theme.text)
                        .frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.control))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 28)
            }
            .frame(width: 122, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .flatRoundSurface(radius: Theme.cardRadius, fill: isSelected ? Theme.surfaceSelected : Theme.card)
        .onTapGesture {
            engine.selectedFolderId = folder.id
        }
    }

    private var activityFooter: some View {
        HStack(spacing: 10) {
            PastelPill(text: L10n.t("activity.last"), bg: Theme.lavBg, fg: Theme.lavFg)
            if let last = engine.events.first {
                let arrow = last.isInbound ? "←" : "→"
                Text("\(last.fileName) (\(ByteFormat.string(last.bytes))) \(arrow) \(last.peerName) · \(last.folderName)")
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.text)
                    .lineLimit(1)
                Spacer()
                Text(last.timestamp, style: .time)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(Theme.textMuted)
            } else {
                Text(L10n.t("activity.none"))
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.textMuted)
                Spacer()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .flatRoundSurface(radius: Theme.subcardRadius, fill: Theme.card)
    }

    // MARK: - Écran 2 : Appareils appairés

    private var devicesScreen: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("device.title"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(Theme.textStrong)
                    Text(L10n.t("device.sub"))
                        .font(.system(size: 12))
                        .foregroundColor(Theme.textMuted)
                }
                Spacer()
                Button { showPairingSheet = true } label: {
                    Text(L10n.t("bar.pair_qr"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Theme.onAccent)
                        .padding(.horizontal, 13)
                        .frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).fill(Theme.accent))
                }
                .buttonStyle(.plain)
            }

            if engine.peers.isEmpty {
                Text(L10n.t("device.empty"))
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(Array(engine.peers.enumerated()), id: \.element.id) { idx, peer in
                            HStack(spacing: 12) {
                                let c = Theme.tileColors(index: idx)
                                Text(peer.monogram)
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(c.1)
                                    .frame(width: 36, height: 36)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(c.0))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(peer.name)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundColor(Theme.textStrong)
                                    Text("\(peer.id) · \(peer.staticHost ?? peer.currentHost ?? L10n.t("device.lan"))")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(Theme.textMuted)
                                }
                                Spacer()
                                PastelPill(
                                    text: peer.isOnline ? L10n.t("device.online") : L10n.t("device.offline"),
                                    bg: peer.isOnline ? Theme.mintBg : Theme.control,
                                    fg: peer.isOnline ? Theme.mintFg : Theme.textMuted
                                )
                                Button {
                                    engine.removePeer(id: peer.id)
                                } label: {
                                    Text(L10n.t("device.remove"))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundColor(Theme.coralFg)
                                        .padding(.horizontal, 10)
                                        .frame(height: 28)
                                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.coralBg))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(12)
                            .flatRoundSurface(radius: Theme.cardRadius, fill: Theme.card)
                        }
                    }
                }
            }

            if !engine.discoveredPeers.isEmpty {
                Text(L10n.t("device.discovered"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.textMuted)
                ForEach(engine.discoveredPeers) { dp in
                    HStack {
                        Text("\(dp.name) (\(dp.id))")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(Theme.textStrong)
                        Spacer()
                        Button(L10n.t("device.pair_btn")) {
                            engine.pairDevice(id: dp.id, name: dp.name, fingerprint: "", host: nil, port: dp.port, platform: dp.platform)
                        }
                    }
                    .padding(10)
                    .flatRoundSurface(radius: Theme.subcardRadius, fill: Theme.card)
                }
            }
        }
    }

    // MARK: - Écran 3 : Journal d'activité

    private var activityScreen: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("activity.title"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(Theme.textStrong)
                    Text(L10n.t("activity.sub"))
                        .font(.system(size: 12))
                        .foregroundColor(Theme.textMuted)
                }
                Spacer()
                if !engine.events.isEmpty {
                    Button {
                        engine.events.removeAll()
                        engine.persist()
                    } label: {
                        Text(L10n.t("activity.clear"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Theme.text)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous).fill(Theme.control))
                    }
                    .buttonStyle(.plain)
                }
            }

            if engine.events.isEmpty {
                Text(L10n.t("activity.none"))
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(engine.events) { ev in
                            HStack(spacing: 12) {
                                Text(ev.timestamp, style: .time)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(Theme.textMuted)
                                Text(ev.fileName)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(Theme.textStrong)
                                Text("· \(ev.folderName)")
                                    .font(.system(size: 12))
                                    .foregroundColor(Theme.textMuted)
                                Spacer()
                                PastelPill(
                                    text: "\(ev.isInbound ? "←" : "→") \(ev.peerName)",
                                    bg: ev.isInbound ? Theme.lavBg : Theme.cyanBg,
                                    fg: ev.isInbound ? Theme.lavFg : Theme.cyanFg
                                )
                                Text(ByteFormat.string(ev.bytes))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundColor(Theme.text)
                                    .frame(width: 72, alignment: .trailing)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .flatRoundSurface(radius: Theme.subcardRadius, fill: Theme.card)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Écran 4 : Conflits

    private var conflictsScreen: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("conflicts.title"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Theme.textStrong)
                Text(L10n.t("conflicts.sub"))
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textMuted)
            }

            if engine.conflicts.isEmpty {
                Text(L10n.t("conflicts.none"))
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(engine.conflicts) { item in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.relativePath)
                                            .font(.system(size: 13.5, weight: .bold))
                                            .foregroundColor(Theme.textStrong)
                                        Text(item.folderName)
                                            .font(.system(size: 11.5))
                                            .foregroundColor(Theme.textMuted)
                                    }
                                    Spacer()
                                    PastelPill(text: L10n.t("conflicts.badge"), bg: Theme.coralBg, fg: Theme.coralFg)
                                }

                                HStack(spacing: 10) {
                                    Button(L10n.t("conflicts.keep_local")) {
                                        engine.resolveConflict(item, keep: "local")
                                    }
                                    Button(L10n.t("conflicts.keep_remote")) {
                                        engine.resolveConflict(item, keep: "remote")
                                    }
                                    Button(L10n.t("conflicts.keep_both")) {
                                        engine.resolveConflict(item, keep: "both")
                                    }
                                }
                            }
                            .padding(14)
                            .flatRoundSurface(radius: Theme.cardRadius, fill: Theme.card)
                        }
                    }
                }
            }
        }
    }
}
