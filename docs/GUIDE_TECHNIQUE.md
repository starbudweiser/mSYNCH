# mSYNCH — Guide technique

Version 1.0.2 · Protocole `mSYNCH-Wire v1`
Auteurs : Starbudweiser & Gemini (Google) · DESKTOP MAC TOOLKIT

## 1. Architecture générale

Le dépôt regroupe deux clients natifs partageant le même protocole binaire TCP (`mSYNCH-Wire v1`) :

- `macos/` : application SwiftUI / AppKit (Swift Package Manager, cible macOS 14+, arm64).
- `android/` : application Kotlin / Jetpack Compose (Gradle 8.9, AGP 8.7.3, minSdk 26, targetSdk 35).

## 2. Identité et sécurité

- La liaison TCP n'est ni chiffrée ni authentifiée : tout pair qui envoie `HELLO` est accepté.
- Chaque nœud génère une clé ou un aléa local au premier démarrage et calcule une empreinte SHA-256.
- L'identifiant lisible (`MSYN-XXXX-XXXX-XXXX`) est dérivé des 12 premiers octets du hash encodés dans un alphabet Base32 sans ambiguïté (`ABCDEFGHJKLMNPQRSTUVWXYZ23456789`).
- Les données persistantes sont stockées dans :
  - macOS production : `~/Library/Application Support/mSYNCH/`
  - macOS développement (`.dev`) : `~/Library/Application Support/mSYNCH.dev/`
  - Android : préférences privées de l'application `fr.stephan.msynch`.

## 3. Protocole `mSYNCH-Wire v1`

Toutes les trames suivent le même cadrage Big-Endian sur TCP (port par défaut `22840`) :

```text
[ 4 octets : longueur N (Big-Endian) ] [ 1 octet : type ] [ N - 1 octets : payload UTF-8 JSON ]
```

Types de messages :

| Code | Nom | Contenu |
| --- | --- | --- |
| `0x01` | `HELLO` | `protocolVersion`, `deviceId`, `deviceName`, `platform`, `fingerprint`, `sharedFolderIds` |
| `0x02` | `INDEX` | `folderId`, `entries[]` (`relativePath`, `size`, `mtimeMs`, `deleted`, `sha256`, `blockHashes[]`) |
| `0x03` | `REQ_BLOCK` | `folderId`, `relativePath`, `blockIndex` |
| `0x04` | `BLOCK_DATA` | `folderId`, `relativePath`, `blockIndex`, `sha256`, `dataBase64` |
| `0x05` | `PING` | Prévu au protocole, non émis pour l'instant |
| `0x06` | `PONG` | Réponse au ping |

Taille maximale de trame : 16 Mo. Taille d'un bloc : 128 Ko (131 072 octets).

## 4. Indexation et écriture atomique

- `FolderIndexer` parcourt récursivement chaque dossier actif toutes les 45 s en excluant les motifs ignorés du dossier (`.DS_Store`, `*.tmp`, `.Trash`, `.msynch-versions`, `*.msynch.tmp`).
- À réception de tous les blocs d'un fichier, chaque bloc est vérifié par SHA-256. Le fichier complet est écrit dans `.<nom>.msynch.tmp`, horodaté avec `mtimeMs`, puis substitué atomiquement au fichier cible. Une version distante n'est demandée que si le fichier local est absent ou plus ancien.

## 5. Découverte réseau

- **macOS :** `NWListener` et `NWBrowser` sur le type Bonjour `_msynch._tcp.` avec enregistrement TXT (`id`, `name`, `platform`).
- **Android :** `NsdManager` enregistrant `_msynch._tcp.` + `ForegroundService` (`SyncService`) pour maintenir la synchronisation en arrière-plan.

## 6. Compilation et tests

- Tests unitaires macOS : `cd macos && swift test` (protocole, indexation, règles d'exclusion, identité/QR, parité des 4 langues).
- Build `.dev` macOS : `DEV=1 ./build_app.sh`.
- Build et installation locale macOS : `/Volumes/OWC 6To/TAF/DEV/_TOOLS/build_all.sh mSYNCH`.
- Build APK Android : `./scripts/build_android_apk.sh` → `dist/mSYNCH-HuionX50.apk`.
- Notarisation macOS (sur accord explicite) : `./release.sh`.
