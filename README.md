# mSYNCH

Synchronisation continue de dossiers en pair-à-pair entre macOS et Android (tablette Huion X50), sans serveur cloud ni binaire tiers.

## About

mSYNCH is a personal peer-to-peer folder synchronization application for macOS (SwiftUI) and Android (Kotlin / Jetpack Compose), built as part of the **DESKTOP MAC TOOLKIT**.

- **Authors:** Starbudweiser & Gemini (Google)
- **License:** MIT License. © 2026 Starbudweiser.
- **Disclaimer:** Provided as is, without warranty.
- **Origin:** Inspired by Syncthing, unaffiliated with its authors.
- In the app: menu **mSYNCH > About mSYNCH**.

## Fonctions principales

- Synchronisation directe sur réseau local (Bonjour / mDNS `_msynch._tcp`) ou via adresse IP / Tailscale (port TCP `22840`).
- Protocole binaire `mSYNCH-Wire v2` sur TLS 1.3, partagé entre macOS (Swift) et Android (Kotlin), découpage en blocs de 128 Ko et vérification SHA-256 à chaque bloc.
- Appairage par QR Code généré sur le Mac et scanné depuis la tablette Android Huion X50.
- Trois modes par dossier : Bidirectionnel, Envoi seul, Réception seule.
- La version la plus récente l'emporte : une version plus ancienne n'écrase jamais un fichier. Les suppressions et les changements de nom ne sont pas transmis.
- Corbeille de versions (`.msynch-versions/`) et détection de conflits sans écrasement silencieux.
- Interface Flat Round Design (Sombre et Clair sable), icône de barre de menus en couleur, quatre langues (`fr`, `en`, `es`, `it`).

## Sécurité

- La liaison est chiffrée en TLS 1.3. Chaque appareil a sa propre clé P-256 et son certificat auto-signé, et les deux côtés doivent présenter le leur.
- Seuls les appareils appairés sont acceptés. Un inconnu est refusé à la poignée de main, avant tout échange de dossiers ou de fichiers.
- Le QR code porte l'empreinte du Mac et un jeton à usage unique, valable tant que la feuille d'appairage est ouverte.
- Un appareil dissocié, depuis le Mac ou la tablette, est refusé définitivement.
- Un chemin reçu ne peut pas sortir du dossier partagé. Un dossier dont la racine a disparu est suspendu.

Les deux appareils doivent exécuter une version avec cette liaison (protocole 2) : elle ne dialogue pas avec les versions publiées jusqu'à 1.0.3, et un appairage fait avec elles est à refaire une fois.

## Installation

### macOS

Compilation et installation locale dans `~/Applications/Applications Personnelles` :

```bash
./build_app.sh
```

Édition de développement isolée (`fr.stephan.msynch.dev`) :

```bash
DEV=1 ./build_app.sh
```

### Android (tablette Huion X50)

Compiler l'APK :

```bash
./scripts/build_android_apk.sh
```

Le fichier généré se trouve dans `dist/mSYNCH-HuionX50.apk`. Copiez-le sur la tablette Huion X50 puis ouvrez-le pour installer l'application (ou installez-le par USB via `adb install -r dist/mSYNCH-HuionX50.apk`).

## Documentation et PDF

- [Guide utilisateur](docs/GUIDE_UTILISATEUR.md) · [User guide](docs/USER_GUIDE_EN.md)
- PDF bilingues : [guide](docs/mSYNCH-guide-FR-EN.pdf), [présentation](docs/mSYNCH-presentation-FR-EN.pdf)
- [Guide technique et architecture](docs/GUIDE_TECHNIQUE.md)

## Support / Soutenir

Si ce projet vous est utile, vous pouvez soutenir le développement sur GitHub Sponsors : https://github.com/sponsors/starbudweiser
