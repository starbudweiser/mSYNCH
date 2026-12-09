# mSYNCH — Guide utilisateur

Version 1.0.0 · macOS 14+ & Android 8+ (Huion X50)
Auteurs : Starbudweiser & Gemini (Google) · DESKTOP MAC TOOLKIT

## 1. Présentation

mSYNCH synchronise vos dossiers directement entre votre Mac et votre tablette Android Huion X50 sur votre réseau Wi-Fi local ou via Tailscale. Vos fichiers ne passent par aucun serveur externe.

Chaque fichier est découpé en blocs de 128 Ko vérifiés par empreinte SHA-256 avant écriture atomique sur disque.

## 2. Premier démarrage sur macOS

1. Ouvrez `mSYNCH.app` depuis `~/Applications/Applications Personnelles`.
2. Autorisez l'accès au réseau local lorsque macOS le demande (nécessaire pour la découverte Bonjour et la liaison avec la tablette).
3. L'icône mSYNCH apparaît en couleur dans la barre de menus :
   - clic gauche : affiche ou masque la fenêtre principale ;
   - clic droit : ouvre le menu rapide (appareils en ligne, analyse immédiate, pause, appairage QR, réglages, À propos, quitter).

## 3. Installer l'APK sur la tablette Huion X50

Deux méthodes sont possibles :

### Méthode A : installation directe sur la tablette

1. Copiez `dist/mSYNCH-HuionX50.apk` sur la tablette (par câble USB, carte SD ou transfert local).
2. Ouvrez le gestionnaire de fichiers de la Huion X50 et touchez `mSYNCH-HuionX50.apk`.
3. Si Android le demande, autorisez l'installation depuis cette source dans les réglages de sécurité.
4. Au premier lancement, accordez l'accès au stockage afin que mSYNCH puisse lire et écrire vos dossiers Krita, références et exports.

### Méthode B : installation par câble USB (ADB)

```bash
adb install -r dist/mSYNCH-HuionX50.apk
```

## 4. Appairer le Mac et la Huion X50

1. Sur le Mac, cliquez sur **Appairer QR** dans la barre supérieure (ou **Mon QR Code** en bas de la colonne gauche).
2. Sur la Huion X50, ouvrez **mSYNCH** et appuyez sur **Scanner QR** en haut à droite.
3. Visez le QR Code affiché sur le Mac. La tablette récupère automatiquement l'identifiant (`MSYN-XXXX-XXXX-XXXX`), l'adresse IP locale et le port (`22840`), puis établit la connexion.
4. Si la caméra n'est pas disponible, passez dans l'onglet **Appareils** sur la tablette, appuyez sur **Saisir IP / ID**, puis recopiez l'identifiant et l'adresse IP locale du Mac.

## 5. Ajouter et partager un dossier

1. Sur le Mac, cliquez sur **+ Ajouter un dossier**.
2. Choisissez le dossier local (aucun fichier existant n'est supprimé lors de la première indexation).
3. Sélectionnez le mode :
   - **Bidirectionnel** : les modifications des deux côtés sont synchronisées (ex. `Croquis & Krita`).
   - **Envoi seul** : le Mac envoie vers la tablette sans accepter de modifications distantes (ex. `Références & Moodboards`).
   - **Réception seule** : le Mac récupère les exports créés sur la tablette (ex. `Exports PNG & PDF`).
4. Cochez **Huion X50** dans la liste des appareils partagés et validez.
5. Sur la tablette, vérifiez que le dossier correspondant utilise le même identifiant de dossier et appuyez sur **Synchroniser**.

## 6. Conflits et corbeille de versions

- **Corbeille de versions :** activée par défaut, elle copie l'ancienne version d'un fichier dans `.msynch-versions/` avant tout remplacement.
- **Conflits :** si un même fichier est modifié simultanément sur le Mac et la tablette, aucune version n'est effacée. La version entrante est enregistrée sous le nom `<fichier>.sync-conflict-<date>-<appareil>.<ext>` et apparaît dans l'onglet **Conflits**, où vous pouvez garder la version locale, la version distante ou les deux.

## 7. Réglages

- **Apparence :** Sombre (par défaut), Clair sable ou Auto.
- **Présence macOS :** Dock, Barre de menus ou Les deux.
- **Langue :** Système (Français, English, Español, Italiano).
- **Port P2P :** `22840` par défaut, modifiable si besoin.
- **Mises à jour :** vérification quotidienne dans GitHub Releases avec contrôle de signature Developer ID.
