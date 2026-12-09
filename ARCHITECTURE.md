# Architecture — mSYNCH (macOS SwiftUI + Android APK Huion X50)

## 1. Vue d'ensemble

**mSYNCH** est une application personnelle de synchronisation continue de dossiers en pair-à-pair (P2P), chiffrée de bout en bout, sans serveur cloud ni binaire tiers.

- **Design retenu :** Flat Round Design (Socle) — sombre `#131316` / `#1c1c1f` / `#232327` / `#2c2c31` avec pastilles pastel (`#84c2ff` accent, `#7dd3e8` cyan, `#8ee6ad` menthe, `#b8a9ff` lavande, `#f9cf87` pêche, `#e2a8f8` lilas, `#f79d9d` corail) et clair sable `#ece3d0` / `#f7f1e3` avec accent orange sable `#e78a4e`.
- **Barre de menus macOS :** icône silhouette en couleur, clic gauche ouvre/ferme la fenêtre, clic droit ouvre le menu via `statusItem.socleShow(menu)`.
- **Auteurs :** Starbudweiser & Gemini (Google).
- **Langues :** `fr` (source), `en`, `es`, `it`. Aucun texte visible en dur.

---

## 2. Arborescence du projet

```text
mSYNCH/
├── macos/                          # Application native SwiftUI / AppKit (SPM)
│   ├── Package.swift               # Cible exécutable mSYNCH + tests unitaires mSYNCHTests
│   ├── Sources/
│   │   ├── mSYNCHApp.swift         # Point d'entrée, NSWindow transparente, barre de titre 36px
│   │   ├── Theme.swift             # Tokens Flat Round (Sombre & Clair sable), marque mSYNCH
│   │   ├── L10n.swift              # Internationalisation 4 langues (fr, en, es, it)
│   │   ├── Presence.swift          # Icône barre de menus couleur + Dock + socleShow
│   │   ├── AboutWindow.swift       # Fenêtre À propos (Socle) + lien Soutenir
│   │   ├── Updater.swift           # Mise à jour auto GitHub Releases + signature Developer ID
│   │   ├── Core/
│   │   │   ├── DeviceIdentity.swift    # Certificat TLS 1.3 auto-signé + ID MSYN-XXXX-XXXX-XXXX
│   │   │   ├── WireProtocol.swift      # Protocole binaire encadré (HELLO, INDEX, REQ_BLOCK, BLOCK, ACK)
│   │   │   ├── P2PTransport.swift      # Network.framework (NWListener + NWConnection TLS 1.3 + Bonjour _msynch._tcp)
│   │   │   ├── FolderIndexer.swift     # FSEvents + scan périodique + découpage 128 Ko + SHA-256
│   │   │   ├── SyncEngine.swift        # Orchestration deltas, transferts, conflits, corbeille de versions
│   │   │   ├── IgnoreRules.swift       # Parseur .msynchignore (.DS_Store, *.tmp…)
│   │   │   └── Store.swift             # Persistance JSON atomique (Application Support/mSYNCH ou mSYNCH.dev)
│   │   └── UI/
│   │       ├── MainView.swift          # Barre 36px, sidebar, KPIs, liste des dossiers, activité
│   │       ├── PairingSheet.swift      # Génération QR Code (CoreImage) + découverte LAN + saisie IP
│   │       ├── FolderSheet.swift       # Ajout / édition de dossier (Bidirectionnel / Envoi / Réception)
│   │       ├── ConflictsView.swift     # Résolution de conflits (garder Mac / Tablette / les deux)
│   │       └── SettingsView.swift      # Général, Réseau & TLS, Mises à jour, À propos
│   └── Tests/
│       └── mSYNCHTests/            # Tests protocole, indexation, conflits, exclusions, 4 langues
├── android/                        # Client Android APK (Kotlin + Jetpack Compose) pour Huion X50
│   ├── settings.gradle.kts
│   ├── build.gradle.kts
│   └── app/
│       ├── build.gradle.kts        # minSdk 26, targetSdk 35, APK signé debug/release
│       └── src/main/
│           ├── AndroidManifest.xml # Permissions réseau, Wi-Fi, MANAGE_EXTERNAL_STORAGE, ForegroundService, Caméra QR
│           └── java/fr/stephan/msynch/
│               ├── MainActivity.kt         # UI Jetpack Compose Flat Round (paysage tablette Huion X50)
│               ├── theme/FlatRoundTheme.kt # Mêmes couleurs exactes Flat Round (sombre + clair sable)
│               ├── core/
│               │   ├── DeviceIdentity.kt   # Certificat TLS 1.3 + ID MSYN-XXXX-XXXX-XXXX
│               │   ├── WireProtocol.kt     # Même protocole binaire mSYNCH-Wire v1 que macOS
│               │   ├── P2PClientServer.kt  # Socket TLS 1.3 + NSD (_msynch._tcp) + IP directe
│               │   ├── FolderIndexer.kt    # Indexation fichiers + SHA-256 par blocs 128 Ko
│               │   ├── SyncService.kt      # ForegroundService Android (synchro continue en arrière-plan)
│               │   └── QrScanner.kt        # Scan QR Code d'appairage (CameraX / ZXing)
│               └── ui/                     # Écrans Dossiers, Appareils, Transferts, Réglages
├── assets/
│   ├── AppIcon-1024.png            # Icône plate (motif blanc #FFFFFF sur fond cyan-bleu)
│   ├── AppIcon.icns                # Icône macOS compilée
│   └── FolderIcon.png              # Icône de dossier bleu nuit (via Socle/outils/icone_dossier.sh)
├── scripts/
│   ├── build_macos.sh              # Build .dev et prod + signature Developer ID (`sign_app.sh`)
│   ├── build_android_apk.sh        # Compilation Gradle → dist/mSYNCH-HuionX50.apk
│   └── release.sh                  # Notarisation (`notarize_app.sh`) et packaging
├── docs/                           # Documentation complète (FR/EN) + génération PDF
└── maquettes/
    ├── maquettes.html              # Maquettes comparatives (3 designs Socle)
    └── maquettes-detaillees.html   # Maquettes détaillées Flat Round (6 écrans)
```

---

## 3. Protocole P2P `mSYNCH-Wire v1`

Conçu pour être 100 % symétrique entre Swift (`Network.framework`) et Kotlin (`SSLServerSocket` / `SSLSocket`), simple à déboguer et fiable sur Wi-Fi LAN ou Tailscale :

1. **Identité & Sécurité :**
   - Chaque appareil génère au premier lancement une paire de clés EC P-256 + certificat X.509 auto-signé.
   - L'identifiant d'appareil (`MSYN-XXXX-XXXX-XXXX`) est dérivé du hash SHA-256 de la clé publique (encodé Base32).
   - Connexion TCP (port par défaut `22840`) encapsulée en **TLS 1.3 mutuel** : chaque pair vérifie l'empreinte du certificat reçu contre sa liste d'appareils appairés (TOFU lors de l'appairage par QR Code).
2. **Découverte :**
   - **LAN :** Bonjour sur macOS (`NWBrowser` / `NWListener` service `_msynch._tcp.`) et NSD (`NsdManager`) sur Android.
   - **Hors LAN / Tailscale :** saisie manuelle ou encodage dans le QR Code de l'adresse IP/hôte fixe.
3. **Format du QR Code d'appairage :**
   - `msynch://pair?id=MSYN-4K8P-9Q2L-7V3R&fp=<sha256_hex>&name=Mac+Studio&host=192.168.1.14&port=22840&token=<nonce>`
4. **Cadrage des messages (Big-Endian) :**
   - `[4 octets longueur][1 octet type][payload JSON ou binaire]`
   - `0x01 HELLO` : version protocole, deviceId, deviceName, liste des folderIds partagés.
   - `0x02 INDEX` : pour un `folderId`, liste des fichiers `{ path, size, mtimeMs, deleted, sha256, blockHashes[] }` (blocs de 128 Ko).
   - `0x03 REQ_BLOCK` : `{ folderId, path, blockIndex }`.
   - `0x04 BLOCK_DATA` : en-tête court + octets bruts du bloc (vérifiés par SHA-256 à réception, écriture dans `.msynch.tmp` puis renommage atomique).
   - `0x05 PING / PONG` : maintien de connexion et mesure de latence.
5. **Gestion des conflits & sécurité des données :**
   - Si un fichier a été modifié des deux côtés depuis le dernier état synchronisé, aucun des deux n'est écrasé : la version entrante est enregistrée en `<nom>.sync-conflict-<date>-<appareil>.<ext>` et signalée dans l'onglet **Conflits**.
   - Option **Corbeille de versions** (`.msynch-versions/`) activée par défaut avant tout remplacement ou suppression distante.

---

## 4. Icônes, Builds et Documentation finale

- **Icône d'appli :** motif vectoriel blanc pur (`#FFFFFF`, règle mode sombre macOS) représentant deux flèches de synchronisation imbriquées dans un cercle doux, sur fond plat dégradé cyan/bleu (`#2ec4b6` → `#0a84ff`), 1024×1024 px sans ombre ni contour.
- **Icône de dossier :** générée par `/Volumes/SKYRIM/TOOLS/DESIGN/Socle/outils/icone_dossier.sh`, appliquée au dossier `mSYNCH` et ajoutée dans iCONIQ (collection « MES APPLICATIONS », nom `mSYNCH`).
- **Cycle macOS :** tests sur `fr.stephan.msynch.dev` (dossier de données isolé), puis mise à jour locale via `build_all.sh mSYNCH`. Aucune notarisation ni push sans accord explicite.
- **APK Android Huion X50 :** compilé localement en APK installable (`dist/mSYNCH-HuionX50.apk`) + notice d'installation directe (USB/ADB ou transfert direct sur la tablette).
- **Documentation & PDF :** guide utilisateur complet + guide technique + PDF mis en page générés en fin de développement.
