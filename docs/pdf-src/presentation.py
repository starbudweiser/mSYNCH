"""mSYNCH, document « Présentation » (FR | EN)."""
from socle_pdf import *

d = Doc("presentation", ("Présentation", "Overview"), "cover-presentation.jpg")
d.cover(("Synchroniser des dossiers entre un Mac et une tablette Android, sur votre réseau et sans serveur.",
         "Sync folders between a Mac and an Android tablet, on your own network and without a server."))
d.toc()

d.opener("1", ("Pourquoi mSYNCH", "Why mSYNCH"),
         ("Des croquis sur la tablette, des références sur le Mac : mSYNCH garde les dossiers à jour des deux côtés.",
          "Sketches on the tablet, references on the Mac: mSYNCH keeps the folders current on both sides."),
         "pourquoi.jpg", ("Présentation", "Overview"))

d.add(title(("Présentation", "Overview"), ("Ce que fait mSYNCH", "What mSYNCH does")) +
      cards([("Liaison directe et chiffrée", "Le Mac et la tablette se parlent en TLS 1.3, sur le Wi-Fi local ou à distance par Tailscale. Aucun serveur ne reçoit vos fichiers.",
              "Direct, encrypted link", "The Mac and the tablet talk over TLS 1.3, on local Wi-Fi or remotely through Tailscale. No server receives your files."),
             ("Trois modes par dossier", "Bidirectionnel, envoi seul ou réception seule, au choix pour chaque dossier.",
              "Three modes per folder", "Bidirectional, send only or receive only, chosen folder by folder."),
             ("Ancienne version gardée", "Avant de remplacer un fichier, mSYNCH copie l'ancien dans .msynch-versions. Une version plus ancienne n'écrase jamais un fichier.",
              "Old version kept", "Before replacing a file, mSYNCH copies the old one into .msynch-versions. An older version never overwrites a file."),
             ("Appairage par QR code", "Le Mac affiche un code, la tablette le scanne. La saisie à la main reste possible.",
              "QR code pairing", "The Mac shows a code and the tablet scans it. Typing the details by hand works too.")]) +
      note(("<b>Appareils appairés seulement.</b> Chaque appareil a son certificat. Un inconnu est refusé avant tout échange, et un appareil dissocié l'est définitivement.",
            "<b>Paired devices only.</b> Each device has its own certificate. A stranger is refused before any exchange, and an unpaired device is refused for good.")),
      ("Présentation", "Overview"))

d.add(title(("Atelier", "Workspace"), ("La fenêtre principale", "The main window")) +
      shot("atelier", ("Les dossiers, leur mode et leur état, avec les appareils à gauche. Données de démonstration.",
                       "Folders with their mode and status, devices on the left. Demo data.")),
      ("Présentation", "Overview"))

d.opener("2", ("Comment ça marche", "How it works"),
         ("Appairer une fois, choisir les dossiers, laisser tourner.",
          "Pair once, choose the folders, let it run."),
         "fonctionnement.jpg", ("Fonctionnement", "How it works"), right=True)

d.add(title(("Fonctionnement", "How it works"), ("En quatre étapes", "In four steps")) +
      steps([("<b>Appairer.</b> Cliquez sur Appairer QR sur le Mac, puis scannez le code avec la tablette.",
              "<b>Pair.</b> Click Pair QR on the Mac, then scan the code with the tablet."),
             ("<b>Ajouter un dossier.</b> Sur le Mac, choisissez le dossier, son mode et la tablette.",
              "<b>Add a folder.</b> On the Mac, choose the folder, its mode and the tablet."),
             ("<b>Accepter sur la tablette.</b> Le dossier proposé se place dans Documents/mSYNCH ou à l'endroit de votre choix.",
              "<b>Accept on the tablet.</b> The offered folder goes to Documents/mSYNCH or wherever you choose."),
             ("<b>Travailler.</b> Les changements partent à l'analyse suivante, toutes les 45 secondes.",
              "<b>Work.</b> Changes go out at the next scan, every 45 seconds.")]),
      ("Fonctionnement", "How it works"))

d.opener("3", ("En bref", "At a glance"),
         ("La fiche technique et les limites.", "Specifications and limits."),
         "bref.jpg", ("En bref", "At a glance"))

d.add(title(("En bref", "At a glance"), ("Fiche technique", "Facts and limits")) +
      table((["Sujet", "Détail"], ["Topic", "Detail"]),
            [(["Version", "1.0.2, licence MIT"], ["Version", "1.0.2, MIT license"]),
             (["Mac", "puce Apple, macOS 14 ou plus"], ["Mac", "Apple silicon, macOS 14 or later"]),
             (["Tablette", "Android 10 ou plus, conçu pour la Huion X50"], ["Tablet", "Android 10 or later, built for the Huion X50"]),
             (["Réseau", "TLS 1.3, port 22840, découverte Bonjour"], ["Network", "TLS 1.3, port 22840, Bonjour discovery"]),
             (["Langues", "français, anglais, espagnol, italien"], ["Languages", "French, English, Spanish, Italian"])]) +
      h3(("Ce que mSYNCH ne fait pas", "What mSYNCH does not do")) +
      bullets([("Il ne chiffre pas les fichiers enregistrés sur les appareils.", "It does not encrypt the files stored on the devices."),
               ("Il ne transmet ni les suppressions ni les changements de nom.", "It does not transmit deletions or renames."),
               ("Il ne vide jamais la corbeille de versions.", "It never empties the version trash.")]),
      ("En bref", "At a glance"))

d.chapter("4", ("Licence et soutien", "License and support"))
d.add(title(("Licence et soutien", "License and support"), ("Libre et gratuit", "Free and open source")) +
      identity("mSYNCH fait partie du DESKTOP MAC TOOLKIT.", "mSYNCH is part of the DESKTOP MAC TOOLKIT.") +
      text(["mSYNCH est publié sous <b>licence MIT</b>, fourni en l'état et sans garantie. Il s'inspire de Syncthing, sans lien avec ses auteurs. Le code est sur <b>github.com/starbudweiser/mSYNCH</b>."],
           ["mSYNCH is released under the <b>MIT license</b>, as is and without warranty. It is inspired by Syncthing and unaffiliated with its authors. The code is at <b>github.com/starbudweiser/mSYNCH</b>."], tags=True) +
      note(("<b>♥ Soutenir le projet</b> : facultatif, aucune fonction n'est bloquée. github.com/sponsors/starbudweiser",
            "<b>♥ Support the project</b>: optional, no feature is locked. github.com/sponsors/starbudweiser")),
      ("Licence", "License"))
