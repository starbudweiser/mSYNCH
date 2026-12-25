package fr.stephan.msynch

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import fr.stephan.msynch.core.*
import fr.stephan.msynch.theme.FlatRoundColors
import fr.stephan.msynch.theme.FlatRoundPalette
import java.util.Locale

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Respect strict de la barre d'icônes système Android (en haut) et de la barre de gestes (en bas)
        WindowCompat.setDecorFitsSystemWindows(window, false)

        val svcIntent = Intent(this, SyncService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(svcIntent)
        } else {
            startService(svcIntent)
        }

        val engine = SyncService.sharedEngine ?: P2PClientServer(applicationContext, DeviceIdentity()).also {
            it.start()
            SyncService.sharedEngine = it
        }

        setContent {
            MSynchPortraitApp(engine)
        }
    }
}

private enum class PortraitTab { FOLDERS, DEVICES, TRANSFERS, SETTINGS }

private object AndroidL10n {
    private val lang = Locale.getDefault().language.lowercase()

    fun t(fr: String, en: String, es: String = en, it: String = en): String = when (lang) {
        "fr" -> fr
        "es" -> es
        "it" -> it
        else -> en
    }

    fun modeLabel(mode: String): String = when (mode) {
        "sendOnly" -> t("Envoi seul", "Send only", "Solo envío", "Solo invio")
        "receiveOnly" -> t("Réception seule", "Receive only", "Solo recepción", "Solo ricezione")
        else -> t("Bidirectionnel", "Bidirectional", "Bidireccional", "Bidirezionale")
    }

    fun formatBytes(bytes: Long): String {
        if (bytes < 1024) return "$bytes o"
        val kb = bytes / 1024.0
        if (kb < 1024) return String.format(Locale.getDefault(), "%.1f Ko", kb)
        val mb = kb / 1024.0
        if (mb < 1024) return String.format(Locale.getDefault(), "%.1f Mo", mb)
        return String.format(Locale.getDefault(), "%.2f Go", mb / 1024.0)
    }
}

@Composable
private fun MSynchPortraitApp(engine: P2PClientServer) {
    val context = LocalContext.current
    val updater = remember { AndroidUpdater(context.applicationContext) }
    val updateState by updater.state.collectAsState()
    LaunchedEffect(Unit) {
        updater.checkDailyIfNeeded()
    }

    var darkTheme by remember { mutableStateOf(true) }
    val p = if (darkTheme) FlatRoundColors.Dark else FlatRoundColors.LightSand

    val folders by engine.folders.collectAsState()
    val offers by engine.remoteOffers.collectAsState()
    val peers by engine.peers.collectAsState()
    val events by engine.events.collectAsState()
    val lastError by engine.lastError.collectAsState()

    var currentTab by remember { mutableStateOf(PortraitTab.FOLDERS) }
    var showPairDialog by remember { mutableStateOf(false) }
    var pairInput by remember { mutableStateOf("") }
    var pairHost by remember { mutableStateOf("") }
    var customOffer by remember { mutableStateOf<RemoteFolderOffer?>(null) }
    var customPathInput by remember { mutableStateOf("") }
    var peerToUnpair by remember { mutableStateOf<AndroidPeer?>(null) }

    val hasAllFilesAccess = remember(currentTab, folders.size) {
        Build.VERSION.SDK_INT < Build.VERSION_CODES.R || Environment.isExternalStorageManager()
    }

    val qrLauncher = rememberLauncherForActivityResult(ScanContract()) { result ->
        val raw = result.contents ?: return@rememberLauncherForActivityResult
        val parsed = DeviceIdentity.parsePairingUri(raw)
        if (parsed != null) {
            engine.pairAndConnect(parsed)
        } else {
            pairInput = raw
            showPairDialog = true
        }
    }

    val onlinePeer = peers.firstOrNull { it.online }

    // Conteneur racine respectant WindowInsets (statusBars en haut, navigationBars en bas)
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(p.bg)
            .statusBarsPadding()
            .navigationBarsPadding()
    ) {
        // Barre supérieure de l'application (strictement sous la barre d'icônes Android)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(54.dp)
                .background(p.side)
                .padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("m", color = p.brandM, fontWeight = FontWeight.Bold, fontSize = 17.sp)
                Text("SYNCH", color = p.textStrong, fontWeight = FontWeight.Bold, fontSize = 17.sp)
            }
            Spacer(Modifier.weight(1f))

            PastelBadge(
                text = if (onlinePeer != null)
                    "${onlinePeer.name} · LAN"
                else
                    AndroidL10n.t("En attente LAN", "Waiting LAN", "Esperando LAN", "In attesa LAN"),
                bg = if (onlinePeer != null) p.mintBg else p.control,
                fg = if (onlinePeer != null) p.mintFg else p.textMuted
            )
            Spacer(Modifier.width(8.dp))

            FlatButton(p, AndroidL10n.t("Scanner QR", "Scan QR", "Escanear QR", "Scansiona QR"), primary = true) {
                val opts = ScanOptions().apply {
                    setPrompt(AndroidL10n.t("Scannez le QR Code affiché sur votre Mac", "Scan QR Code shown on your Mac", "Escanea el código QR que muestra tu Mac", "Scansiona il codice QR mostrato sul Mac"))
                    setBeepEnabled(false)
                    setOrientationLocked(false)
                }
                qrLauncher.launch(opts)
            }
        }
        Box(modifier = Modifier.fillMaxWidth().height(0.5.dp).background(p.border))

        // Corps principal portrait
        Box(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 12.dp)
        ) {
            when (currentTab) {
                PortraitTab.FOLDERS -> {
                    LazyColumn(
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                        modifier = Modifier.fillMaxSize()
                    ) {
                        // Bannière d'erreur de synchronisation/stockage si présente
                        val errMsg = lastError
                        if (errMsg != null) {
                            item {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(14.dp))
                                        .background(p.card)
                                        .border(0.5.dp, p.border, RoundedCornerShape(14.dp))
                                        .padding(12.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    PastelBadge(AndroidL10n.t("Erreur", "Error", "Error", "Errore"), p.coralBg, p.coralFg)
                                    Text(errMsg, color = p.text, fontSize = 11.5.sp, modifier = Modifier.weight(1f))
                                    FlatButton(p, "OK", primary = false) { engine.clearError() }
                                }
                            }
                        }

                        // Bannière mise à jour disponible (si détectée sur GitHub Releases)
                        val availVer = updateState.availableVersion
                        if (availVer != null) {
                            item {
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(14.dp))
                                        .background(p.card)
                                        .border(0.5.dp, p.border, RoundedCornerShape(14.dp))
                                        .padding(14.dp),
                                    verticalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        PastelBadge(
                                            AndroidL10n.t("Mise à jour v$availVer", "Update v$availVer", "Actualización v$availVer", "Aggiornamento v$availVer"),
                                            p.cyanBg,
                                            p.cyanFg
                                        )
                                        Text(
                                            updateState.statusMessage,
                                            color = p.textMuted,
                                            fontSize = 11.5.sp,
                                            modifier = Modifier.weight(1f),
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    }
                                    if (updateState.isDownloading) {
                                        LinearProgressIndicator(
                                            progress = { updateState.downloadProgress },
                                            modifier = Modifier.fillMaxWidth().height(5.dp).clip(CircleShape),
                                            color = p.accent,
                                            trackColor = p.control
                                        )
                                    }
                                    FlatButton(
                                        p,
                                        if (updateState.isDownloading)
                                            AndroidL10n.t("Téléchargement…", "Downloading…", "Descargando…", "Download…")
                                        else
                                            AndroidL10n.t("Télécharger et installer", "Download & install", "Descargar e instalar", "Scarica e installa"),
                                        primary = true
                                    ) {
                                        updater.downloadAndInstall()
                                    }
                                }
                            }
                        }

                        // Bannière permission stockage Android 11+ si manquante
                        if (!hasAllFilesAccess && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            item {
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(14.dp))
                                        .background(p.card)
                                        .border(0.5.dp, p.border, RoundedCornerShape(14.dp))
                                        .padding(14.dp),
                                    verticalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        PastelBadge(
                                            AndroidL10n.t("Accès stockage requis", "Storage access needed", "Se necesita acceso al almacenamiento", "Serve l'accesso all'archiviazione"),
                                            p.peachBg,
                                            p.peachFg
                                        )
                                    }
                                    Text(
                                        AndroidL10n.t(
                                            "Autorisez l'accès aux fichiers pour enregistrer les dossiers synchronisés sur votre Huion X50.",
                                            "Grant all-files access so mSYNCH can save synced folders on your Huion X50.", "Autoriza el acceso a los archivos para guardar las carpetas sincronizadas en tu Huion X50.", "Consenti l'accesso ai file per salvare le cartelle sincronizzate sulla Huion X50."),
                                        color = p.textMuted,
                                        fontSize = 12.sp
                                    )
                                    FlatButton(p, AndroidL10n.t("Autoriser le stockage", "Allow storage access", "Permitir almacenamiento", "Consenti archiviazione"), primary = true) {
                                        val intent = Intent(
                                            Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                                            Uri.parse("package:${context.packageName}")
                                        )
                                        context.startActivity(intent)
                                    }
                                }
                            }
                        }

                        // 1. Dossiers partagés par le Mac (auto-détectés via HELLO)
                        if (offers.isNotEmpty()) {
                            item {
                                Row(
                                    modifier = Modifier.fillMaxWidth().padding(top = 2.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Text(
                                        AndroidL10n.t("PARTAGÉS PAR LE MAC (${offers.size})", "SHARED BY MAC (${offers.size})", "COMPARTIDAS POR EL MAC (${offers.size})", "CONDIVISE DAL MAC (${offers.size})"),
                                        color = p.textMuted,
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.Bold,
                                        modifier = Modifier.weight(1f)
                                    )
                                    PastelBadge(AndroidL10n.t("Auto-détecté", "Auto-detected", "Detectado", "Rilevato"), p.lavBg, p.lavFg)
                                }
                            }

                            itemsIndexed(offers) { idx, offer ->
                                val tile = if (idx % 2 == 0) p.lavBg to p.lavFg else p.cyanBg to p.cyanFg
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(14.dp))
                                        .background(p.card)
                                        .border(0.5.dp, p.border, RoundedCornerShape(14.dp))
                                        .padding(13.dp),
                                    verticalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                                    ) {
                                        Box(
                                            modifier = Modifier
                                                .size(38.dp)
                                                .clip(RoundedCornerShape(11.dp))
                                                .background(tile.first),
                                            contentAlignment = Alignment.Center
                                        ) {
                                            Text(
                                                offer.name.take(2).uppercase(),
                                                color = tile.second,
                                                fontWeight = FontWeight.Bold,
                                                fontSize = 13.sp
                                            )
                                        }
                                        Column(Modifier.weight(1f)) {
                                            Text(
                                                offer.name,
                                                color = p.textStrong,
                                                fontWeight = FontWeight.SemiBold,
                                                fontSize = 14.sp,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis
                                            )
                                            Text(
                                                "${offer.peerName} · ${AndroidL10n.modeLabel(offer.mode)} · ${offer.fileCount} ${AndroidL10n.t("fichiers", "files", "archivos", "file")} (${AndroidL10n.formatBytes(offer.totalBytes)})",
                                                color = p.textMuted,
                                                fontSize = 11.5.sp,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis
                                            )
                                        }
                                    }
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        Box(Modifier.weight(1f)) {
                                            FlatButton(p, AndroidL10n.t("Accepter (auto)", "Accept (auto)", "Aceptar (auto)", "Accetta (auto)"), primary = true, fullWidth = true) {
                                                engine.acceptRemoteOffer(offer)
                                            }
                                        }
                                        Box(Modifier.weight(1f)) {
                                            FlatButton(p, AndroidL10n.t("Choisir dossier…", "Choose folder…", "Elegir carpeta…", "Scegli cartella…"), primary = false, fullWidth = true) {
                                                customOffer = offer
                                                customPathInput = engine.defaultPathForFolder(offer.name)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 2. En-tête Mes dossiers synchronisés
                        item {
                            Row(
                                modifier = Modifier.fillMaxWidth().padding(top = 4.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text(
                                    AndroidL10n.t("MES DOSSIERS SYNCHRONISÉS (${folders.size})", "MY SYNCED FOLDERS (${folders.size})", "MIS CARPETAS SINCRONIZADAS (${folders.size})", "LE MIE CARTELLE SINCRONIZZATE (${folders.size})"),
                                    color = p.textMuted,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Bold,
                                    modifier = Modifier.weight(1f)
                                )
                                FlatButton(p, AndroidL10n.t("Synchroniser", "Sync now", "Sincronizar", "Sincronizza"), primary = false) {
                                    engine.scanAllFolders(requestRemoteSync = true)
                                }
                            }
                        }

                        if (folders.isEmpty() && offers.isEmpty()) {
                            item {
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(14.dp))
                                        .background(p.card)
                                        .border(0.5.dp, p.border, RoundedCornerShape(14.dp))
                                        .padding(18.dp),
                                    verticalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    Text(
                                        AndroidL10n.t("Aucun dossier synchronisé", "No synced folders yet", "Ninguna carpeta sincronizada", "Nessuna cartella sincronizzata"),
                                        color = p.textStrong,
                                        fontWeight = FontWeight.SemiBold,
                                        fontSize = 14.sp
                                    )
                                    Text(
                                        AndroidL10n.t(
                                            "Appuyez sur « Scanner QR » en haut à droite pour relier votre Mac. Tous les dossiers partagés côté Mac apparaîtront ici automatiquement.",
                                            "Tap “Scan QR” at top right to link your Mac. All folders shared on your Mac will appear here automatically.", "Toca «Escanear QR» arriba a la derecha para vincular tu Mac. Las carpetas compartidas en el Mac aparecerán aquí.", "Tocca «Scansiona QR» in alto a destra per collegare il Mac. Le cartelle condivise sul Mac compariranno qui."),
                                        color = p.textMuted,
                                        fontSize = 12.5.sp
                                    )
                                }
                            }
                        }

                        itemsIndexed(folders) { idx, folder ->
                            val tile = when (idx % 4) {
                                0 -> p.cyanBg to p.cyanFg
                                1 -> p.mintBg to p.mintFg
                                2 -> p.lavBg to p.lavFg
                                else -> p.peachBg to p.peachFg
                            }
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(14.dp))
                                    .background(if (!folder.paused && folder.progress < 0.99f) p.selected else p.card)
                                    .border(0.5.dp, p.border, RoundedCornerShape(14.dp))
                                    .clickable { engine.togglePause(folder.id) }
                                    .padding(13.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .size(38.dp)
                                            .clip(RoundedCornerShape(11.dp))
                                            .background(tile.first),
                                        contentAlignment = Alignment.Center
                                    ) {
                                        Text(
                                            folder.name.take(2).uppercase(),
                                            color = tile.second,
                                            fontWeight = FontWeight.Bold,
                                            fontSize = 13.sp
                                        )
                                    }
                                    Column(Modifier.weight(1f)) {
                                        Text(
                                            folder.name,
                                            color = p.textStrong,
                                            fontWeight = FontWeight.SemiBold,
                                            fontSize = 14.sp,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                        Text(
                                            folder.localPath,
                                            color = p.textMuted,
                                            fontFamily = FontFamily.Monospace,
                                            fontSize = 10.5.sp,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    }
                                    PastelBadge(
                                        text = when {
                                            folder.missing -> AndroidL10n.t("Suspendu", "Suspended", "Suspendida", "Sospesa")
                                            folder.paused -> AndroidL10n.t("En pause", "Paused", "En pausa", "In pausa")
                                            folder.progress < 0.99f -> "${(folder.progress * 100).toInt()} %"
                                            else -> AndroidL10n.t("✓ À jour", "✓ Up to date", "✓ Al día", "✓ Aggiornato")
                                        },
                                        bg = when {
                                            folder.missing -> p.coralBg
                                            folder.paused -> p.peachBg
                                            folder.progress < 0.99f -> p.cyanBg
                                            else -> p.mintBg
                                        },
                                        fg = when {
                                            folder.missing -> p.coralFg
                                            folder.paused -> p.peachFg
                                            folder.progress < 0.99f -> p.cyanFg
                                            else -> p.mintFg
                                        }
                                    )
                                }

                                if (!folder.paused && folder.progress < 0.99f) {
                                    LinearProgressIndicator(
                                        progress = { folder.progress },
                                        modifier = Modifier.fillMaxWidth().height(5.dp).clip(CircleShape),
                                        color = p.accent,
                                        trackColor = p.control
                                    )
                                }

                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween
                                ) {
                                    Text(
                                        folder.activeFile ?: "${folder.fileCount} ${AndroidL10n.t("fichiers", "files", "archivos", "file")} · ${AndroidL10n.formatBytes(folder.totalBytes)}",
                                        color = p.textMuted,
                                        fontSize = 11.sp
                                    )
                                    Text(
                                        AndroidL10n.modeLabel(folder.mode),
                                        color = p.textMuted,
                                        fontSize = 11.sp
                                    )
                                }
                            }
                        }

                        // 3. Carte identité Huion X50 en bas
                        item {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(14.dp))
                                    .background(p.card)
                                    .border(0.5.dp, p.border, RoundedCornerShape(14.dp))
                                    .padding(12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(36.dp)
                                        .clip(RoundedCornerShape(10.dp))
                                        .background(p.lilacBg),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text("X50", color = p.lilacFg, fontWeight = FontWeight.Bold, fontSize = 11.5.sp)
                                }
                                Column(Modifier.weight(1f)) {
                                    Text(
                                        "${engine.identity.defaultName} · ${AndroidL10n.t("Service actif", "Service running", "Servicio activo", "Servizio attivo")}",
                                        color = p.textStrong,
                                        fontWeight = FontWeight.SemiBold,
                                        fontSize = 13.sp
                                    )
                                    Text(
                                        "ID : ${engine.identity.deviceId}",
                                        color = p.accentText,
                                        fontFamily = FontFamily.Monospace,
                                        fontSize = 11.sp
                                    )
                                }
                                PastelBadge("Port 22840", p.control, p.textMuted)
                            }
                        }
                    }
                }

                PortraitTab.DEVICES -> {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxSize()) {
                        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                AndroidL10n.t("Appareils appairés", "Paired devices", "Dispositivos vinculados", "Dispositivi associati"),
                                color = p.textStrong,
                                fontSize = 16.sp,
                                fontWeight = FontWeight.Bold,
                                modifier = Modifier.weight(1f)
                            )
                            FlatButton(p, AndroidL10n.t("Saisir IP / ID", "Enter IP / ID", "Introducir IP / ID", "Inserisci IP / ID"), primary = true) {
                                showPairDialog = true
                            }
                        }
                        if (peers.isEmpty()) {
                            Text(
                                AndroidL10n.t("Aucun Mac appairé. Scannez le QR Code affiché sur votre Mac ou saisissez son IP locale.", "No paired Mac. Scan the QR Code shown on your Mac or enter its local IP.", "Ningún Mac vinculado. Escanea el código QR del Mac o introduce su IP local.", "Nessun Mac associato. Scansiona il codice QR del Mac o inserisci il suo IP locale."),
                                color = p.textMuted,
                                fontSize = 13.sp
                            )
                        } else {
                            LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                itemsIndexed(peers) { _, peer ->
                                    Column(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clip(RoundedCornerShape(14.dp))
                                            .background(p.card)
                                            .border(0.5.dp, p.border, RoundedCornerShape(14.dp))
                                            .clickable {
                                                if (peer.host.isNotBlank()) engine.connectToPeer(peer.host, peer.port, peer.id)
                                            }
                                            .padding(14.dp),
                                        verticalArrangement = Arrangement.spacedBy(6.dp)
                                    ) {
                                        Row(verticalAlignment = Alignment.CenterVertically) {
                                            Text(peer.name, color = p.textStrong, fontWeight = FontWeight.SemiBold, fontSize = 14.sp, modifier = Modifier.weight(1f))
                                            PastelBadge(
                                                text = if (peer.online) AndroidL10n.t("En ligne", "Online", "En línea", "Online") else AndroidL10n.t("Hors ligne", "Offline", "Sin conexión", "Offline"),
                                                bg = if (peer.online) p.mintBg else p.control,
                                                fg = if (peer.online) p.mintFg else p.textMuted
                                            )
                                        }
                                        Row(verticalAlignment = Alignment.CenterVertically) {
                                            Text(
                                                "${peer.id} · ${peer.host}:${peer.port}",
                                                color = p.textMuted,
                                                fontFamily = FontFamily.Monospace,
                                                fontSize = 11.sp,
                                                modifier = Modifier.weight(1f)
                                            )
                                            Spacer(Modifier.width(8.dp))
                                            DangerButton(p, AndroidL10n.t("Dissocier", "Unpair", "Desvincular", "Dissocia")) {
                                                peerToUnpair = peer
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                PortraitTab.TRANSFERS -> {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxSize()) {
                        Text(
                            AndroidL10n.t("Transferts récents", "Recent transfers", "Transferencias recientes", "Trasferimenti recenti"),
                            color = p.textStrong,
                            fontSize = 16.sp,
                            fontWeight = FontWeight.Bold
                        )
                        if (events.isEmpty()) {
                            Text(AndroidL10n.t("Aucun transfert récent.", "No recent transfers.", "No hay transferencias recientes.", "Nessun trasferimento recente."), color = p.textMuted)
                        } else {
                            LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                itemsIndexed(events) { _, ev ->
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clip(RoundedCornerShape(12.dp))
                                            .background(p.card)
                                            .padding(12.dp),
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        Column(Modifier.weight(1f)) {
                                            Text(ev.fileName, color = p.textStrong, fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
                                            Text("${ev.time} · ${ev.folderName}", color = p.textMuted, fontSize = 11.sp)
                                        }
                                        PastelBadge("← ${ev.peerName}", p.lavBg, p.lavFg)
                                    }
                                }
                            }
                        }
                    }
                }

                PortraitTab.SETTINGS -> {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxSize()) {
                        Text(
                            AndroidL10n.t("Réglages", "Settings", "Ajustes", "Impostazioni"),
                            color = p.textStrong,
                            fontSize = 16.sp,
                            fontWeight = FontWeight.Bold
                        )
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(14.dp))
                                .background(p.card)
                                .border(0.5.dp, p.border, RoundedCornerShape(14.dp))
                                .padding(14.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(AndroidL10n.t("Apparence Flat Round", "Flat Round theme", "Apariencia Flat Round", "Aspetto Flat Round"), color = p.text, modifier = Modifier.weight(1f))
                            FlatButton(
                                p,
                                if (darkTheme) AndroidL10n.t("Clair sable", "Light Sand", "Claro arena", "Chiaro sabbia") else AndroidL10n.t("Sombre", "Dark", "Oscuro", "Scuro"),
                                primary = true
                            ) {
                                darkTheme = !darkTheme
                            }
                        }
                        // Carte Mises à jour automatiques (GitHub Releases)
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(14.dp))
                                .background(p.card)
                                .border(0.5.dp, p.border, RoundedCornerShape(14.dp))
                                .padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Column(Modifier.weight(1f)) {
                                    Text(
                                        AndroidL10n.t("Mises à jour automatiques", "Automatic updates", "Actualizaciones automáticas", "Aggiornamenti automatici"),
                                        color = p.textStrong,
                                        fontWeight = FontWeight.SemiBold,
                                        fontSize = 13.5.sp
                                    )
                                    Text(
                                        AndroidL10n.t(
                                            "Vérification quotidienne sur GitHub Releases",
                                            "Daily check on GitHub Releases", "Comprobación diaria en GitHub Releases", "Controllo giornaliero su GitHub Releases"),
                                        color = p.textMuted,
                                        fontSize = 11.5.sp
                                    )
                                }
                                Switch(
                                    checked = updateState.autoUpdate,
                                    onCheckedChange = { updater.setAutoUpdate(it) },
                                    colors = SwitchDefaults.colors(
                                        checkedThumbColor = p.onAccent,
                                        checkedTrackColor = p.accent
                                    )
                                )
                            }
                            Text(updateState.statusMessage, color = p.textMuted, fontSize = 12.sp)
                            if (updateState.isDownloading) {
                                LinearProgressIndicator(
                                    progress = { updateState.downloadProgress },
                                    modifier = Modifier.fillMaxWidth().height(5.dp).clip(CircleShape),
                                    color = p.accent,
                                    trackColor = p.control
                                )
                            }
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                FlatButton(
                                    p,
                                    if (updateState.isChecking)
                                        AndroidL10n.t("Vérification…", "Checking…", "Comprobando…", "Controllo…")
                                    else
                                        AndroidL10n.t("Rechercher", "Check now", "Buscar", "Cerca"),
                                    primary = updateState.availableVersion == null
                                ) {
                                    updater.checkNow()
                                }
                                val avail = updateState.availableVersion
                                if (avail != null) {
                                    FlatButton(
                                        p,
                                        AndroidL10n.t("Installer v$avail", "Install v$avail", "Instalar v$avail", "Installa v$avail"),
                                        primary = true
                                    ) {
                                        updater.downloadAndInstall()
                                    }
                                }
                            }
                        }

                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(14.dp))
                                .background(p.card)
                                .border(0.5.dp, p.border, RoundedCornerShape(14.dp))
                                .padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Text("mSYNCH Android v${updateState.currentVersion}", color = p.textStrong, fontWeight = FontWeight.SemiBold)
                            Text("Starbudweiser & Gemini (Google)", color = p.text, fontSize = 12.sp)
                            Text("DESKTOP MAC TOOLKIT · MIT License © 2026", color = p.textMuted, fontSize = 11.sp)
                        }
                    }
                }
            }
        }

        // Barre de navigation basse (4 onglets symétriques portrait)
        Box(modifier = Modifier.fillMaxWidth().height(0.5.dp).background(p.border))
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(p.side)
                .padding(horizontal = 10.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            BottomTabItem(
                p, PortraitTab.FOLDERS, AndroidL10n.t("Dossiers", "Folders", "Carpetas", "Cartelle"),
                selected = currentTab == PortraitTab.FOLDERS,
                modifier = Modifier.weight(1f)
            ) { currentTab = PortraitTab.FOLDERS }

            BottomTabItem(
                p, PortraitTab.DEVICES, AndroidL10n.t("Appareils", "Devices", "Dispositivos", "Dispositivi"),
                selected = currentTab == PortraitTab.DEVICES,
                modifier = Modifier.weight(1f)
            ) { currentTab = PortraitTab.DEVICES }

            BottomTabItem(
                p, PortraitTab.TRANSFERS, AndroidL10n.t("Transferts", "Transfers", "Transferencias", "Trasferimenti"),
                selected = currentTab == PortraitTab.TRANSFERS,
                modifier = Modifier.weight(1f)
            ) { currentTab = PortraitTab.TRANSFERS }

            BottomTabItem(
                p, PortraitTab.SETTINGS, AndroidL10n.t("Réglages", "Settings", "Ajustes", "Impostazioni"),
                selected = currentTab == PortraitTab.SETTINGS,
                modifier = Modifier.weight(1f)
            ) { currentTab = PortraitTab.SETTINGS }
        }
    }

    // Dialogue appairage manuel IP / ID
    if (showPairDialog) {
        AlertDialog(
            onDismissRequest = { showPairDialog = false },
            containerColor = p.main,
            title = { Text(AndroidL10n.t("Appairer votre Mac", "Pair your Mac", "Vincular tu Mac", "Associa il Mac"), color = p.textStrong) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                        value = pairInput,
                        onValueChange = { pairInput = it },
                        label = { Text(AndroidL10n.t("URI msynch://pair?... ou ID Mac", "msynch://pair?... URI or Mac ID", "URI msynch://pair?... o ID del Mac", "URI msynch://pair?... o ID del Mac")) },
                        singleLine = true
                    )
                    OutlinedTextField(
                        value = pairHost,
                        onValueChange = { pairHost = it },
                        label = { Text(AndroidL10n.t("IP locale du Mac (ex. 192.168.1.14)", "Mac local IP (e.g. 192.168.1.14)", "IP local del Mac (p. ej. 192.168.1.14)", "IP locale del Mac (es. 192.168.1.14)")) },
                        singleLine = true
                    )
                }
            },
            confirmButton = {
                FlatButton(p, AndroidL10n.t("Connecter", "Connect", "Conectar", "Connetti"), primary = true) {
                    val parsed = DeviceIdentity.parsePairingUri(pairInput)
                    if (parsed != null) {
                        engine.pairAndConnect(parsed)
                    } else if (pairInput.isNotBlank() || pairHost.isNotBlank()) {
                        val id = pairInput.trim().ifBlank { "MAC-${pairHost.trim()}" }
                        engine.pairAndConnect(PairingUri(id, "", "Mac", pairHost.trim().ifBlank { null }, 22840))
                    }
                    showPairDialog = false
                }
            },
            dismissButton = {
                FlatButton(p, AndroidL10n.t("Annuler", "Cancel", "Cancelar", "Annulla"), primary = false) { showPairDialog = false }
            }
        )
    }

    // Confirmation : la dissociation est définitive
    peerToUnpair?.let { peer ->
        AlertDialog(
            onDismissRequest = { peerToUnpair = null },
            containerColor = p.main,
            title = { Text(AndroidL10n.t("Refuser ce Mac définitivement ?", "Refuse this Mac for good?", "¿Rechazar este Mac para siempre?", "Rifiutare questo Mac per sempre?"), color = p.textStrong) },
            text = { Text("${peer.name} · ${peer.id}", color = p.textMuted, fontSize = 12.sp) },
            confirmButton = {
                DangerButton(p, AndroidL10n.t("Dissocier", "Unpair", "Desvincular", "Dissocia")) {
                    engine.unpair(peer.id)
                    peerToUnpair = null
                }
            },
            dismissButton = {
                FlatButton(p, AndroidL10n.t("Annuler", "Cancel", "Cancelar", "Annulla"), primary = false) { peerToUnpair = null }
            }
        )
    }

    // Dialogue choix du chemin local pour un dossier proposé par le Mac
    customOffer?.let { offer ->
        AlertDialog(
            onDismissRequest = { customOffer = null },
            containerColor = p.main,
            title = { Text(offer.name, color = p.textStrong) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        AndroidL10n.t("Dossier de destination sur la Huion X50 :", "Destination folder on Huion X50:", "Carpeta de destino en la Huion X50:", "Cartella di destinazione sulla Huion X50:"),
                        color = p.textMuted,
                        fontSize = 12.sp
                    )
                    OutlinedTextField(
                        value = customPathInput,
                        onValueChange = { customPathInput = it },
                        singleLine = true
                    )
                }
            },
            confirmButton = {
                FlatButton(p, AndroidL10n.t("Accepter", "Accept", "Aceptar", "Accetta"), primary = true) {
                    engine.acceptRemoteOffer(offer, customPathInput.trim())
                    customOffer = null
                }
            },
            dismissButton = {
                FlatButton(p, AndroidL10n.t("Annuler", "Cancel", "Cancelar", "Annulla"), primary = false) { customOffer = null }
            }
        )
    }
}

@Composable
private fun BottomTabItem(
    p: FlatRoundPalette,
    tab: PortraitTab,
    label: String,
    selected: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    val tint = if (selected) p.accentText else p.textMuted
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(13.dp))
            .background(if (selected) p.selected else Color.Transparent)
            .clickable(onClick = onClick)
            .padding(vertical = 9.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(5.dp)
    ) {
        PortraitTabIcon(tab = tab, tint = tint, modifier = Modifier.size(26.dp))
        Text(
            label,
            color = if (selected) p.textStrong else p.textMuted,
            fontSize = 11.5.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
            maxLines = 1
        )
    }
}

@Composable
private fun PortraitTabIcon(tab: PortraitTab, tint: Color, modifier: Modifier = Modifier) {
    Canvas(modifier = modifier) {
        val w = size.width
        val h = size.height
        val stroke = Stroke(width = w * 0.085f, cap = StrokeCap.Round, join = StrokeJoin.Round)
        when (tab) {
            PortraitTab.FOLDERS -> {
                val path = Path().apply {
                    moveTo(w * 0.12f, h * 0.28f)
                    lineTo(w * 0.12f, h * 0.78f)
                    lineTo(w * 0.88f, h * 0.78f)
                    lineTo(w * 0.88f, h * 0.34f)
                    lineTo(w * 0.48f, h * 0.34f)
                    lineTo(w * 0.39f, h * 0.22f)
                    lineTo(w * 0.12f, h * 0.22f)
                    close()
                }
                drawPath(path = path, color = tint, style = stroke)
            }
            PortraitTab.DEVICES -> {
                // Écran Mac / Tablette
                drawRoundRect(
                    color = tint,
                    topLeft = Offset(w * 0.12f, h * 0.18f),
                    size = Size(w * 0.76f, h * 0.52f),
                    cornerRadius = CornerRadius(w * 0.10f, w * 0.10f),
                    style = stroke
                )
                drawLine(tint, Offset(w * 0.34f, h * 0.84f), Offset(w * 0.66f, h * 0.84f), strokeWidth = stroke.width, cap = StrokeCap.Round)
                drawLine(tint, Offset(w * 0.50f, h * 0.70f), Offset(w * 0.50f, h * 0.84f), strokeWidth = stroke.width, cap = StrokeCap.Round)
            }
            PortraitTab.TRANSFERS -> {
                // Flèche montante (gauche)
                drawLine(tint, Offset(w * 0.32f, h * 0.80f), Offset(w * 0.32f, h * 0.20f), strokeWidth = stroke.width, cap = StrokeCap.Round)
                drawLine(tint, Offset(w * 0.16f, h * 0.36f), Offset(w * 0.32f, h * 0.20f), strokeWidth = stroke.width, cap = StrokeCap.Round)
                drawLine(tint, Offset(w * 0.48f, h * 0.36f), Offset(w * 0.32f, h * 0.20f), strokeWidth = stroke.width, cap = StrokeCap.Round)
                // Flèche descendante (droite)
                drawLine(tint, Offset(w * 0.68f, h * 0.20f), Offset(w * 0.68f, h * 0.80f), strokeWidth = stroke.width, cap = StrokeCap.Round)
                drawLine(tint, Offset(w * 0.52f, h * 0.64f), Offset(w * 0.68f, h * 0.80f), strokeWidth = stroke.width, cap = StrokeCap.Round)
                drawLine(tint, Offset(w * 0.84f, h * 0.64f), Offset(w * 0.68f, h * 0.80f), strokeWidth = stroke.width, cap = StrokeCap.Round)
            }
            PortraitTab.SETTINGS -> {
                // 3 curseurs réglages
                val ys = listOf(h * 0.25f, h * 0.50f, h * 0.75f)
                val xs = listOf(w * 0.36f, w * 0.66f, w * 0.42f)
                val r = w * 0.09f
                for (i in 0..2) {
                    val y = ys[i]
                    val x = xs[i]
                    drawLine(tint, Offset(w * 0.14f, y), Offset(x - r, y), strokeWidth = stroke.width, cap = StrokeCap.Round)
                    drawLine(tint, Offset(x + r, y), Offset(w * 0.86f, y), strokeWidth = stroke.width, cap = StrokeCap.Round)
                    drawCircle(tint, radius = r, center = Offset(x, y), style = stroke)
                }
            }
        }
    }
}

@Composable
private fun PastelBadge(text: String, bg: Color, fg: Color) {
    Box(
        modifier = Modifier
            .clip(CircleShape)
            .background(bg)
            .padding(horizontal = 9.dp, vertical = 4.dp)
    ) {
        Text(text, color = fg, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
    }
}

/** Action destructrice : pastille corail, comme « Dissocier » sur le Mac. */
@Composable
private fun DangerButton(p: FlatRoundPalette, label: String, onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(9.dp))
            .background(p.coralBg)
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(label, color = p.coralFg, fontSize = 12.sp, fontWeight = FontWeight.Medium, maxLines = 1)
    }
}

@Composable
private fun FlatButton(
    p: FlatRoundPalette,
    label: String,
    primary: Boolean,
    fullWidth: Boolean = false,
    onClick: () -> Unit
) {
    Box(
        modifier = Modifier
            .then(if (fullWidth) Modifier.fillMaxWidth() else Modifier)
            .clip(RoundedCornerShape(9.dp))
            .background(if (primary) p.accent else p.control)
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(
            label,
            color = if (primary) p.onAccent else p.text,
            fontSize = 12.sp,
            fontWeight = if (primary) FontWeight.SemiBold else FontWeight.Medium,
            maxLines = 1
        )
    }
}
