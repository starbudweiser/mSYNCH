"""mSYNCH, document « Guide d'utilisation » (FR | EN)."""
from socle_pdf import *

d = Doc("guide", ("Guide d'utilisation", "User Guide"), "cover-guide.jpg")
d.cover(("Installer, appairer, partager des dossiers et comprendre ce qui se passe quand un fichier change.",
         "Install, pair, share folders and know what happens when a file changes."))
d.toc()

# 1
d.opener("1", ("Installer et relier", "Install and link"),
         ("Le Mac, la tablette, puis le QR code.", "The Mac, the tablet, then the QR code."),
         "relier.jpg", ("Installation", "Setup"))

d.add(title(("Installation", "Setup"), ("Sur le Mac et la tablette", "On the Mac and the tablet")) +
      steps([("<b>Mac.</b> Ouvrez mSYNCH et autorisez l'accès au réseau local. L'icône de la barre de menus ouvre la fenêtre ; un clic droit ouvre le menu.",
              "<b>Mac.</b> Open mSYNCH and allow local network access. The menu bar icon opens the window; a right-click opens the menu."),
             ("<b>Tablette.</b> Ouvrez le fichier mSYNCH-HuionX50.apk, autorisez l'installation, puis touchez Autoriser le stockage.",
              "<b>Tablet.</b> Open the mSYNCH-HuionX50.apk file, allow the install, then tap Allow storage access."),
             ("<b>Appairer.</b> Sur le Mac, Appairer QR. Sur la tablette, Scanner QR. Laissez le code affiché jusqu'à « En ligne ».",
              "<b>Pair.</b> On the Mac, Pair QR. On the tablet, Scan QR. Keep the code up until it says “Online”."),
             ("<b>Sans caméra.</b> Onglet Appareils de la tablette, Saisir IP / ID : recopiez l'identifiant et l'adresse IP du Mac, puis saisissez celui de la tablette sur le Mac.",
              "<b>No camera.</b> Tablet's Devices tab, Enter IP / ID: type the Mac's ID and IP address, then enter the tablet's ID on the Mac.")]) +
      note(("<b>Sécurité.</b> Liaison chiffrée (TLS 1.3), certificats vérifiés des deux côtés, appareils inconnus refusés avant tout échange. Les versions publiées jusqu'à 1.0.3 ne l'ont pas : mettez les deux à jour et scannez à nouveau.",
            "<b>Security.</b> Encrypted link (TLS 1.3), certificates checked on both sides, unknown devices refused before any exchange. Releases up to 1.0.3 lack this: update both and scan again.")),
      ("Installation", "Setup"))

d.add(title(("Appareils", "Devices"), ("Qui est en ligne", "Who is online")) +
      shot("appareils", ("Dissocier, sur le Mac ou dans l'onglet Appareils de la tablette, refuse l'autre appareil définitivement. Données de démonstration.",
                         "Unpair, on the Mac or in the tablet's Devices tab, refuses the other device for good. Demo data.")),
      ("Appareils", "Devices"))

# 2
d.opener("2", ("Partager des dossiers", "Share folders"),
         ("Choisir, filtrer et suivre.", "Choose, filter and follow."),
         "dossiers.jpg", ("Dossiers", "Folders"), right=True)

d.add(title(("Dossiers", "Folders"), ("La liste", "The list")) +
      shot_marked("atelier", [(10, 15), (9.5, 87), (61, 27), (58, 45), (95, 45)],
                  [("Les quatre écrans : dossiers, appareils, journal, conflits.", "The four screens: folders, devices, log, conflicts."),
                   ("Cet appareil, son identifiant et son QR code.", "This device, its ID and its QR code."),
                   ("Fichiers suivis, débit et dossiers à jour.", "Tracked files, transfer rate and up-to-date folders."),
                   ("Chaque dossier avec son mode, ses appareils et son état.", "Each folder with its mode, devices and status."),
                   ("Le menu ⋯ analyse, met en pause, modifie ou retire. Retirer un dossier ne supprime aucun fichier.", "The ⋯ menu rescans, pauses, edits or removes. Removing a folder deletes no file.")]),
      ("Dossiers", "Folders"))

d.add(title(("Dossiers", "Folders"), ("Ajouter un dossier", "Add a folder")) +
      shot_side("dossier",
                "<p>Donnez un nom, choisissez le dossier puis le mode, vu depuis le Mac.</p><ul><li><b>Bidirectionnel</b> : dans les deux sens.</li><li><b>Envoi seul</b> : le Mac envoie et ignore le retour.</li><li><b>Réception seule</b> : le Mac reçoit et n'envoie rien.</li></ul><p>Les motifs ignorés (*.tmp, cache…) s'appliquent côté Mac.</p>",
                "<p>Name it, choose the folder, then the mode, seen from the Mac.</p><ul><li><b>Bidirectional</b>: both ways.</li><li><b>Send only</b>: the Mac sends and ignores what comes back.</li><li><b>Receive only</b>: the Mac receives and sends nothing.</li></ul><p>Ignore patterns (*.tmp, cache…) apply on the Mac side.</p>",
                width="68mm") +
      note(("Sur la tablette, acceptez le dossier sous « Partagés par le Mac ». Toucher un dossier le met en pause ou le relance.",
            "On the tablet, accept the folder under “Shared by Mac”. Tapping a folder pauses or resumes it.")),
      ("Dossiers", "Folders"))

# 3
d.opener("3", ("Protéger les fichiers", "Keep files safe"),
         ("Quelle version l'emporte, et où retrouver l'ancienne.", "Which version wins, and where to find the old one."),
         "securite.jpg", ("Fichiers", "Files"))

d.add(title(("Fichiers", "Files"), ("Ce qui se passe quand un fichier change", "What happens when a file changes")) +
      table((["Cas", "Résultat"], ["Case", "Result"]),
            [(["Version reçue plus récente", "elle remplace le fichier, l'ancien part dans .msynch-versions"], ["Incoming version is newer", "it replaces the file and the old one goes to .msynch-versions"]),
             (["Version reçue plus ancienne", "ignorée"], ["Incoming version is older", "ignored"]),
             (["Plus récente, à moins d'une minute d'écart", "le Mac crée un fichier .sync-conflict et le signale"], ["Newer, less than a minute apart", "the Mac creates a .sync-conflict file and reports it"]),
             (["Suppression ou changement de nom", "non transmis : le fichier revient depuis l'autre appareil"], ["Deletion or rename", "not transmitted: the file comes back from the other device"]),
             (["Vieux fichier remis avec sa date", "non envoyé : enregistrez-le à nouveau"], ["Old file put back with its date", "not sent: save it again"])]) +
      note(("La corbeille se règle par dossier sur le Mac (activée au départ) et reste toujours active sur la tablette. Elle n'est jamais vidée. Gardez l'heure automatique sur les deux appareils.",
            "On the Mac the trash is set per folder (on by default); on the tablet it is always on. It is never emptied. Keep automatic time on both devices.")),
      ("Fichiers", "Files"))

d.add(title(("Conflits", "Conflicts"), ("Choisir la bonne version", "Choose the right version")) +
      shot("conflits", ("Garder la version locale (elle prend la date du jour et la tablette l'adopte), la version distante, ou les deux. Une copie de conflit déjà reçue par la tablette se supprime aussi là-bas.",
                        "Keep the local version (it takes today's date and the tablet picks it up), the remote one, or both. A conflict copy the tablet already received must be deleted there too.")),
      ("Conflits", "Conflicts"))

d.add(title(("Journal", "Log"), ("Les fichiers reçus", "Received files")) +
      shot("journal", ("Le journal liste ce que le Mac a reçu. La tablette a son onglet Transferts.",
                       "The log lists what the Mac received. The tablet has its own Transfers tab.")),
      ("Journal", "Log"))

# 4
d.opener("4", ("Réglages et mises à jour", "Settings and updates"),
         ("Ce qui se change, et où.", "What you can change, and where."),
         "reglages.jpg", ("Réglages", "Settings"), right=True)

d.add(title(("Réglages", "Settings"), ("Sur le Mac", "On the Mac")) +
      shot_side("reglages",
                "<ul><li><b>Apparence</b> : Sombre au départ, Clair ou Auto.</li><li><b>Langue</b> : Système, français, anglais, espagnol, italien.</li><li><b>Nom</b> et <b>port</b> (22840).</li><li><b>Découverte Bonjour</b>.</li><li><b>Mises à jour</b> depuis GitHub, signature Developer ID vérifiée.</li></ul>",
                "<ul><li><b>Appearance</b>: Dark by default, Light or Auto.</li><li><b>Language</b>: System, French, English, Spanish, Italian.</li><li><b>Name</b> and <b>port</b> (22840).</li><li><b>Bonjour discovery</b>.</li><li><b>Updates</b> from GitHub, Developer ID signature checked.</li></ul>",
                width="68mm") +
      identity("mSYNCH · DESKTOP MAC TOOLKIT", "mSYNCH · DESKTOP MAC TOOLKIT") +
      note(("La tablette suit la langue d'Android. Ses mises à jour se confirment dans la fenêtre d'installation d'Android.",
            "The tablet follows the Android language. You confirm its updates in the Android installer.")),
      ("Réglages", "Settings"))
