# Architecture — mSYNCH (macOS SwiftUI + Android APK Huion X50)

## 1. Vue d'ensemble

**mSYNCH** est une application personnelle de synchronisation continue de dossiers en pair-à-pair (P2P), sans serveur cloud ni binaire tiers. La liaison est en TLS 1.3 à authentification mutuelle.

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
│   │   │   ├── DeviceIdentity.swift    # Clé P-256 + ID MSYN-XXXX-XXXX-XXXX
│   │   │   │   ├── PeerSecurity.swift      # Certificat, liste des appareils autorisés, options TLS
│   │   │   ├── WireProtocol.swift      # Protocole binaire encadré (HELLO, INDEX, REQ_BLOCK, BLOCK, PAIR)
│   │   │   ├── P2PTransport.swift      # Network.framework (NWListener + NWConnection TLS 1.3 + Bonjour _msynch._tcp)
│   │   │   ├── FolderIndexer.swift     # Analyse toutes les 45 s + découpage 128 Ko + SHA-256
│   │   │   ├── SyncEngine.swift        # Orchestration deltas, transferts, conflits, corbeille de versions
│   │   │   ├── IgnoreRules.swift       # Motifs ignorés par dossier (.DS_Store, *.tmp…)
│   │   │   └── Store.swift             # Persistance JSON atomique (Application Support/mSYNCH ou mSYNCH.dev)
│   │   └── UI/
│   │       ├── MainView.swift          # Barre 36px, sidebar, KPIs, liste des dossiers, activité
│   │       ├── PairingSheet.swift      # Génération QR Code (CoreImage) + découverte LAN + saisie IP
│   │       ├── FolderSheet.swift       # Ajout / édition de dossier (Bidirectionnel / Envoi / Réception)
│   │       ├── ConflictsView.swift     # Résolution de conflits (garder Mac / Tablette / les deux)
│   │       └── SettingsView.swift      # Apparence, langue, nom, port, Bonjour, mises à jour
│   └── Tests/
│       └── mSYNCHTests/            # Tests protocole, indexation, conflits, exclusions, 4 langues
├── android/                        # Client Android APK (Kotlin + Jetpack Compose) pour Huion X50
│   ├── settings.gradle.kts
│   ├── build.gradle.kts
│   └── app/
│       ├── build.gradle.kts        # minSdk 29, targetSdk 35, APK signé debug/release
│       └── src/main/
│           ├── AndroidManifest.xml # Permissions réseau, Wi-Fi, MANAGE_EXTERNAL_STORAGE, ForegroundService, Caméra QR
│           └── java/fr/stephan/msynch/
│               ├── MainActivity.kt         # UI Jetpack Compose Flat Round (paysage tablette Huion X50)
│               ├── theme/FlatRoundTheme.kt # Mêmes couleurs exactes Flat Round (sombre + clair sable)
│               ├── core/
│               │   ├── DeviceIdentity.kt   # Clé P-256 du Keystore Android, ID MSYN-XXXX-XXXX-XXXX
│               │   ├── PeerSecurity.kt     # Empreintes, appareils autorisés, TLS 1.3
│               │   ├── WireProtocol.kt     # Même protocole binaire mSYNCH-Wire v2 que macOS
│               │   ├── P2PClientServer.kt  # Socket TLS + NSD (_msynch._tcp) + IP directe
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

## 3. Protocole P2P `mSYNCH-Wire v2`

Symétrique entre Swift (`Network.framework`) et Kotlin (`SSLSocket`).

1. **Identité :**
   - Chaque appareil a une clé P-256 et un certificat auto-signé. Mac : clé dans `identity.json` (droits 600), certificat reconstruit en mémoire, rien dans le trousseau. Android : clé non exportable du Keystore.
   - Empreinte = SHA-256 de la clé publique (X puis Y, 64 octets). L'identifiant `MSYN-XXXX-XXXX-XXXX` en reprend 60 bits.
2. **Transport :** TLS 1.3 seulement, port `22840`, certificat exigé des deux côtés, sans reprise de session. Aucune autorité de certification : la clé publique est comparée à l'empreinte épinglée. La liste est revérifiée à chaque trame reçue.
3. **Appairage :**
   - QR : `msynch://pair?id=…&fp=<64 hex>&name=…&host=…&port=22840&token=<32 hex>`.
   - La tablette épingle `fp`, se connecte et envoie `PAIR {token, deviceName, platform}`. Le Mac n'accepte un certificat inconnu que si la feuille d'appairage est ouverte, limite sa première trame à 4 Ko, n'envoie rien avant le bon jeton, puis épingle l'empreinte. Le jeton sert une fois et expire à la fermeture de la feuille ou après 10 minutes.
   - Saisie manuelle : l'identifiant tapé (60 bits de l'empreinte) sert d'épinglage, des deux côtés. L'empreinte complète est retenue au premier contact.
   - Dissociation (Mac, ou onglet Appareils de la tablette après confirmation) : identifiant et empreinte rejoignent la liste `revoked`, sans retour possible.
4. **Découverte :** Bonjour sur macOS, NSD sur Android. L'annonce n'est pas authentifiée ; elle ne sert qu'à trouver l'adresse. La tablette ne contacte que les appareils déjà appairés.
5. **Trames (Big-Endian) :** `[4 octets longueur][1 octet type][payload JSON]`
   - `0x01 HELLO`, `0x02 INDEX`, `0x03 REQ_BLOCK`, `0x04 BLOCK_DATA` (blocs de 128 Ko vérifiés par SHA-256), `0x05 PING`, `0x06 PONG`, `0x07 PAIR`.
6. **Chemins et dossiers :** chemins relatifs sans `..` ni `.msynch-versions`, liens symboliques qui sortent du dossier refusés et non indexés, motifs ignorés ni écrits ni servis. Racine absente : dossier suspendu, rien n'est recréé ; il repart quand elle revient.
7. **Versions et conflits :**
   - Une version distante n'est appliquée que si le fichier local est absent ou plus ancien (date de modification).
   - Mac : si elle est plus récente à moins de 60 s d'écart, elle est enregistrée en `<nom>.sync-conflict-<date>-<appareil>.<ext>` et signalée dans **Conflits**.
   - **Corbeille de versions** (`.msynch-versions/`) avant tout remplacement : option par dossier sur le Mac, toujours active sur la tablette. Les suppressions ne sont pas transmises.

---

## 4. Icônes, Builds et Documentation finale

- **Icône d'appli :** motif vectoriel blanc pur (`#FFFFFF`, règle mode sombre macOS) représentant deux flèches de synchronisation imbriquées dans un cercle doux, sur fond plat dégradé cyan/bleu (`#2ec4b6` → `#0a84ff`), 1024×1024 px sans ombre ni contour.
- **Icône de dossier :** générée par `/Volumes/SKYRIM/TOOLS/DESIGN/Socle/outils/icone_dossier.sh`, appliquée au dossier `mSYNCH` et ajoutée dans iCONIQ (collection « MES APPLICATIONS », nom `mSYNCH`).
- **Cycle macOS :** tests sur `fr.stephan.msynch.dev` (dossier de données isolé), puis mise à jour locale via `build_all.sh mSYNCH`. Aucune notarisation ni push sans accord explicite.
- **APK Android Huion X50 :** compilé localement en APK installable (`dist/mSYNCH-HuionX50.apk`) + notice d'installation directe (USB/ADB ou transfert direct sur la tablette).
- **Documentation & PDF :** guide utilisateur complet + guide technique + PDF mis en page générés en fin de développement.
