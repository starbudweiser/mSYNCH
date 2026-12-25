# mSYNCH — Guide technique

Version 1.0.2 · Protocole `mSYNCH-Wire v2`
Auteurs : Starbudweiser & Gemini (Google) · DESKTOP MAC TOOLKIT

## 1. Architecture générale

Le dépôt regroupe deux clients natifs partageant le même protocole binaire sur TLS 1.3 (`mSYNCH-Wire v2`) :

- `macos/` : application SwiftUI / AppKit (Swift Package Manager, cible macOS 14+, arm64).
- `android/` : application Kotlin / Jetpack Compose (Gradle 8.9, AGP 8.7.3, minSdk 29, targetSdk 35).

## 2. Identité et sécurité

- TLS 1.3 à authentification mutuelle. Chaque appareil a une clé P-256 et un certificat auto-signé ; l'autre côté épingle la clé publique. Pas d'autorité de certification ni de reprise de session.
- Empreinte : SHA-256 de la clé publique (64 octets). L'identifiant `MSYN-XXXX-XXXX-XXXX` vient de ses 12 premiers octets, dans l'alphabet `ABCDEFGHJKLMNPQRSTUVWXYZ23456789` (60 bits).
- Un pair hors liste échoue à la poignée de main. Seule exception : pendant que la feuille d'appairage du Mac est ouverte, un certificat inconnu peut envoyer une trame `PAIR` avec le jeton du QR code. Le Mac ne lui envoie rien avant.
- La dissociation se fait depuis le Mac ou depuis l'onglet Appareils de la tablette. Un appareil dissocié est inscrit dans `revoked` (identifiant et empreinte) et n'est plus jamais accepté.
- Les chemins reçus restent dans le dossier partagé, liens symboliques compris. Une racine absente suspend le dossier.
- L'identifiant saisi à la main vaut épinglage sur 60 bits jusqu'au premier contact. Le QR code, qui porte l'empreinte entière, est plus sûr.
- Les annonces Bonjour ne sont pas authentifiées. Avant d'appairer un appareil « découvert » sur le Mac, comparez son identifiant à celui affiché sur la tablette.
- Les données persistantes sont stockées dans :
  - macOS production : `~/Library/Application Support/mSYNCH/`
  - macOS développement (`.dev`) : `~/Library/Application Support/mSYNCH.dev/`
  - Android : préférences privées de l'application `fr.stephan.msynch` ; la clé est dans le Keystore.

## 3. Protocole `mSYNCH-Wire v1`

Toutes les trames suivent le même cadrage Big-Endian sur la liaison TLS (port par défaut `22840`) :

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
| `0x07` | `PAIR` | `token`, `deviceName`, `platform` (appairage par QR code) |

Taille maximale de trame : 16 Mo. Taille d'un bloc : 128 Ko (131 072 octets).

## 4. Indexation et écriture atomique

- `FolderIndexer` parcourt récursivement chaque dossier actif toutes les 45 s en excluant les motifs ignorés du dossier (`.DS_Store`, `*.tmp`, `.Trash`, `.msynch-versions`, `*.msynch.tmp`).
- À réception de tous les blocs d'un fichier, chaque bloc est vérifié par SHA-256. Le fichier complet est écrit dans `.<nom>.msynch.tmp`, horodaté avec `mtimeMs`, puis substitué atomiquement au fichier cible. Une version distante n'est demandée que si le fichier local est absent ou plus ancien.

## 5. Découverte réseau

- **macOS :** `NWListener` et `NWBrowser` sur le type Bonjour `_msynch._tcp.` avec enregistrement TXT (`id`, `name`, `platform`).
- **Android :** `NsdManager` enregistrant `_msynch._tcp.` + `ForegroundService` (`SyncService`) pour maintenir la synchronisation en arrière-plan.

## 6. Compilation et tests

- Tests unitaires macOS : `cd macos && swift test` (protocole, indexation, règles d'exclusion, identité/QR, parité des 4 langues, liaison TLS, refus des pairs, chemins).
- Tests unitaires Android : `gradle testReleaseUnitTest` dans `android/` (TLS, refus des pairs, chemins).
- Build `.dev` macOS : `DEV=1 ./build_app.sh`.
- Build et installation locale macOS : `/Volumes/OWC 6To/TAF/DEV/_TOOLS/build_all.sh mSYNCH`.
- Build APK Android : `./scripts/build_android_apk.sh` → `dist/mSYNCH-HuionX50.apk`.
- Notarisation macOS (sur accord explicite) : `./release.sh`.
