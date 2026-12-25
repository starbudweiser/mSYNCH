# mSYNCH, guide utilisateur

Version 1.0.2 · Mac avec puce Apple, macOS 14 ou plus · Android 10 ou plus (tablette Huion X50)
Starbudweiser & Gemini (Google) · DESKTOP MAC TOOLKIT · Licence MIT

mSYNCH synchronise des dossiers entre votre Mac et votre tablette sur le réseau Wi-Fi local, ou à distance par Tailscale. Aucun serveur ne reçoit vos fichiers.

## La sécurité

La liaison entre le Mac et la tablette est chiffrée (TLS 1.3) et chacun vérifie le certificat de l'autre. Un appareil que vous n'avez pas appairé est refusé avant de voir le moindre dossier. Un chemin reçu ne peut pas sortir du dossier partagé.

Les versions publiées jusqu'à 1.0.3 n'ont pas cette protection et ne se connectent pas à celle-ci. Mettez à jour les deux appareils, puis scannez à nouveau le QR code : vos dossiers restent en place.

## Installer

### Mac

1. Ouvrez `mSYNCH.app`.
2. Autorisez l'accès au réseau local quand macOS le demande.
3. L'icône mSYNCH apparaît dans la barre de menus. Un clic ouvre la fenêtre. Un clic droit ouvre le menu : appareils, analyse de tous les dossiers, pause, appairage, réglages, À propos, quitter.

### Tablette

1. Copiez l'APK `mSYNCH-HuionX50.apk` sur la tablette et ouvrez-le. Autorisez l'installation depuis cette source si Android le demande. Par câble, la commande est `adb install -r mSYNCH-HuionX50.apk`.
2. Au premier lancement, touchez **Autoriser le stockage** pour que mSYNCH puisse lire et écrire vos dossiers.

## Relier le Mac et la tablette

1. Sur le Mac, cliquez sur **Appairer QR**.
2. Sur la tablette, touchez **Scanner QR** et visez le code. Gardez la fenêtre du code ouverte jusqu'à ce que la tablette passe **En ligne**. Le code contient l'identifiant du Mac, son empreinte, son adresse, le port et un jeton qui ne sert qu'une fois.

Sans caméra, ouvrez l'onglet **Appareils** de la tablette, touchez **Saisir IP / ID** et recopiez l'identifiant (`MSYN-XXXX-XXXX-XXXX`) et l'adresse IP du Mac. Cette saisie manuelle utilise le port `22840`. Sur le Mac, ouvrez **Appairer QR** et saisissez l'identifiant affiché en bas de l'onglet **Dossiers** de la tablette : les deux appareils doivent se connaître.

## Partager un dossier

1. Sur le Mac, cliquez sur **+ Ajouter un dossier**, donnez un nom et choisissez le dossier.
2. Choisissez le mode, vu depuis le Mac :
   - **Bidirectionnel** : les fichiers vont dans les deux sens.
   - **Envoi seul** : le Mac envoie et ignore ce qui vient de la tablette.
   - **Réception seule** : le Mac reçoit et n'envoie rien.
3. Cochez la tablette dans **Partager avec**, puis validez.
4. Sur la tablette, le dossier apparaît sous « Partagés par le Mac ». **Accepter (auto)** le place dans `Documents/mSYNCH/`, **Choisir dossier…** permet d'indiquer un autre chemin.

Un dossier introuvable (disque débranché, dossier déplacé) est marqué **Suspendu**. mSYNCH ne le recrée pas et le reprend à son retour.

Toucher un dossier sur la tablette le met en pause ou le relance. Sur le Mac, le menu **⋯** d'un dossier permet de l'analyser, de le mettre en pause, de le modifier ou de le retirer. Retirer un dossier ne supprime aucun fichier.

## Comment les fichiers circulent

Chaque appareil analyse ses dossiers toutes les 45 secondes. **Tout analyser** sur le Mac et **Synchroniser** sur la tablette le font tout de suite. Les fichiers sont découpés en blocs de 128 Ko, chacun vérifié par son empreinte SHA-256.

- La version la plus récente l'emporte, d'après la date de modification. Une version plus ancienne n'écrase jamais un fichier. Laissez l'heure automatique sur les deux appareils.
- Les suppressions et les changements de nom ne sont pas transmis. Un fichier supprimé d'un côté revient depuis l'autre. Supprimez-le sur les deux appareils, en mettant le dossier en pause pendant ce temps.
- Si vous remettez en place un vieux fichier qui garde son ancienne date, il ne sera pas envoyé. Ouvrez-le et enregistrez-le pour lui donner la date du jour.

## Conflits

Quand le Mac reçoit une version plus récente que la sienne, mais modifiée à moins d'une minute d'écart, il ne remplace rien. Il enregistre la version reçue à côté, sous le nom `<fichier>.sync-conflict-<date>-<appareil>.<ext>`, et la signale dans **Conflits**. Cela peut aussi arriver si vous enregistrez deux fois de suite sur la tablette en moins d'une minute.

- **Garder la version locale** supprime la copie et donne à votre fichier la date du jour, pour que la tablette l'adopte.
- **Garder la version distante** remplace votre fichier par la copie.
- **Conserver les deux fichiers** garde l'original et la copie.

La copie de conflit est un fichier comme les autres : si la tablette l'a déjà reçue, supprimez-la aussi là-bas.

## Corbeille de versions

Avant de remplacer un fichier, mSYNCH copie l'ancienne version dans le dossier `.msynch-versions/`, avec la date dans le nom. Sur le Mac, l'option se règle par dossier et elle est activée au départ. La tablette le fait toujours. Rien n'est vidé automatiquement : surveillez la place prise. Ce dossier est masqué dans le Finder (`⌘⇧.` pour l'afficher).

## Journal et appareils

**Journal d'activité** liste les fichiers reçus par le Mac, et **Effacer l'historique** le vide. La tablette montre ses réceptions dans **Transferts**.

**Appareils appairés** indique qui est en ligne. **Dissocier** coupe la liaison et refuse cet appareil définitivement, même avec un nouveau QR code. La tablette a le même bouton dans son onglet **Appareils**, avec une confirmation, pour refuser un Mac. Dans les deux cas, pour relier à nouveau les deux appareils, il faut effacer les données de l'application sur la tablette, ce qui lui donne une nouvelle identité et oublie ses dossiers. Si un dossier n'était partagé qu'avec l'appareil retiré, il est mis en pause.

## Réglages du Mac

Apparence (Sombre au départ, Clair ou Auto), langue (Système, français, anglais, espagnol, italien), nom de l'appareil, port (`22840`), découverte Bonjour et mises à jour automatiques. **Motifs ignorés**, dans la fiche de chaque dossier, exclut des fichiers côté Mac, par exemple `*.tmp, cache`. La tablette ignore de son côté les fichiers système et les `*.tmp`.

La tablette suit la langue d'Android. Son bouton d'apparence passe du sombre au clair sable, et le choix revient au sombre au lancement suivant.

## Mises à jour et données

Les mises à jour viennent des releases GitHub. Sur le Mac, la signature Developer ID est vérifiée avant l'installation. Sur la tablette, Android demande confirmation.

Le Mac garde ses réglages dans `~/Library/Application Support/mSYNCH/`. La réception d'un fichier très volumineux demande autant de mémoire que sa taille.
