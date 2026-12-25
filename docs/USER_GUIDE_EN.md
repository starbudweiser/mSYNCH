# mSYNCH user guide

Version 1.0.2 · Apple silicon Mac, macOS 14 or later · Android 10 or later (Huion X50 tablet)
Starbudweiser & Gemini (Google) · DESKTOP MAC TOOLKIT · MIT License

mSYNCH syncs folders between your Mac and your tablet over your local Wi-Fi network, or remotely through Tailscale. No server receives your files.

## Security

The link between the Mac and the tablet is encrypted (TLS 1.3), and each side checks the other's certificate. A device you have not paired is turned away before it sees any folder. A received path cannot leave the shared folder.

Releases up to 1.0.3 do not have this protection and cannot connect to this one. Update both devices, then scan the QR code again. Your folders stay where they are.

## Install

### Mac

1. Open `mSYNCH.app`.
2. Allow local network access when macOS asks.
3. The mSYNCH icon appears in the menu bar. A click opens the window. A right-click opens the menu: devices, scan all folders, pause, pairing, settings, About, quit.

### Tablet

1. Copy the `mSYNCH-HuionX50.apk` file to the tablet and open it. Allow installs from this source if Android asks. Over a cable, the command is `adb install -r mSYNCH-HuionX50.apk`.
2. On first launch, tap **Allow storage access** so that mSYNCH can read and write your folders.

## Link the Mac and the tablet

1. On the Mac, click **Pair QR**.
2. On the tablet, tap **Scan QR** and point it at the code. Keep the code window open until the tablet shows **Online**. The code holds the Mac's ID, fingerprint, address, port and a single-use token.

Without a camera, open the tablet's **Devices** tab, tap **Enter IP / ID** and type the Mac's ID (`MSYN-XXXX-XXXX-XXXX`) and IP address. Manual entry uses port `22840`. On the Mac, open **Pair QR** and type the ID shown at the bottom of the tablet's **Folders** tab: each device has to know the other.

## Share a folder

1. On the Mac, click **+ Add folder**, name it and choose the folder.
2. Choose the mode, seen from the Mac:
   - **Bidirectional**: files travel both ways.
   - **Send only**: the Mac sends and ignores what comes from the tablet.
   - **Receive only**: the Mac receives and sends nothing.
3. Tick the tablet under **Share with**, then confirm.
4. On the tablet the folder appears under "Shared by Mac". **Accept (auto)** puts it in `Documents/mSYNCH/`, **Choose folder…** lets you give another path.

A folder that cannot be found (unplugged drive, moved folder) is marked **Suspended**. mSYNCH does not recreate it and picks it up again when it returns.

Tapping a folder on the tablet pauses or resumes it. On the Mac, a folder's **⋯** menu rescans, pauses, edits or removes it. Removing a folder deletes no file.

## How files travel

Each device scans its folders every 45 seconds. **Scan all** on the Mac and **Sync now** on the tablet do it at once. Files are cut into 128 KB blocks, each checked against its SHA-256 hash.

- The newer version wins, going by modification date. An older version never overwrites a file. Keep automatic time on both devices.
- Deletions and renames are not transmitted. A file deleted on one side comes back from the other. Delete it on both devices, with the folder paused while you do.
- An old file put back with its original date is not sent. Open and save it to give it today's date.

## Conflicts

When the Mac receives a version newer than its own but changed less than a minute apart, it replaces nothing. It saves the incoming version next to yours as `<file>.sync-conflict-<date>-<device>.<ext>` and lists it under **Conflicts**. This can also happen if you save twice within a minute on the tablet.

- **Keep local version** deletes the copy and gives your file today's date, so the tablet picks it up.
- **Keep remote version** replaces your file with the copy.
- **Keep both files** keeps the original and the copy.

The conflict copy is a file like any other: if the tablet already received it, delete it there too.

## Version trash

Before replacing a file, mSYNCH copies the old version into the `.msynch-versions/` folder, with the date in the name. On the Mac you set this per folder and it starts enabled. The tablet always does it. Nothing is emptied automatically, so keep an eye on disk space. The folder is hidden in Finder (`⌘⇧.` shows it).

## Log and devices

**Activity log** lists the files received by the Mac, and **Clear history** empties it. The tablet shows what it received under **Transfers**.

**Paired devices** shows who is online. **Unpair** cuts the link and refuses that device for good, even with a new QR code. The tablet has the same button in its **Devices** tab, with a confirmation, to refuse a Mac. Either way, to link the two devices again you have to clear the app's data on the tablet, which gives it a new identity and makes it forget its folders. A folder that was shared only with the removed device is paused.

## Mac settings

Appearance (Dark by default, Light or Auto), language (System, French, English, Spanish, Italian), device name, port (`22840`), Bonjour discovery and automatic updates. **Ignore patterns**, in each folder's sheet, excludes files on the Mac side, for example `*.tmp, cache`. The tablet skips system files and `*.tmp` on its own.

The tablet follows the Android language. Its appearance button switches from dark to light sand, and it is dark again at the next launch.

## Updates and data

Updates come from GitHub releases. The Mac checks the Developer ID signature before installing. On the tablet, Android asks you to confirm.

The Mac keeps its settings in `~/Library/Application Support/mSYNCH/`. Receiving a very large file takes as much memory as the file's size.
