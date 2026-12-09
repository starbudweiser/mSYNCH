#!/bin/zsh
# Construit « mSYNCH.app », la signe avec Developer ID et l'installe dans ~/Applications/Applications Personnelles.
# DEV=1 : édition de développement « mSYNCH Dev.app » (fr.stephan.msynch.dev, données remises à zéro), jamais installée.
set -euo pipefail
cd "$(dirname "$0")"

APP="mSYNCH.app"
BUNDLE_ID="fr.stephan.msynch"

if [ -n "${DEV:-}" ]; then
  APP="mSYNCH Dev.app"
  BUNDLE_ID="fr.stephan.msynch.dev"
  NO_INSTALL=1
  defaults delete "$BUNDLE_ID" 2>/dev/null || true
  rm -rf "$HOME/Library/Application Support/mSYNCH.dev"
fi

DEST="${INSTALL_DIR:-$HOME/Applications/Applications Personnelles}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# 1. Compilation Swift release
(
  cd macos
  swift build -c release --build-system native
)
BIN_DIR="$(cd macos && swift build -c release --build-system native --show-bin-path)"
cp "$BIN_DIR/mSYNCH" "$APP/Contents/MacOS/mSYNCH"
chmod +x "$APP/Contents/MacOS/mSYNCH"

# 2. Icône et Info.plist
if [ -f assets/AppIcon.icns ]; then
  cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi
cp macos/Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP/Contents/Info.plist"
if [ -n "${DEV:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleName mSYNCH Dev" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName mSYNCH Dev" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleURLTypes:0:CFBundleURLSchemes:0 msynch-dev" "$APP/Contents/Info.plist"
fi

# 3. Signature Developer ID
SIGN_APP="/Volumes/OWC 6To/TAF/DEV/_TOOLS/sign_app.sh"
if [ -x "$SIGN_APP" ]; then
  "$SIGN_APP" "$APP"
else
  codesign --force --deep -s - "$APP"
fi

# 4. Installation locale
if [ -z "${NO_INSTALL:-}" ]; then
  mkdir -p "$DEST"
  pkill -x mSYNCH 2>/dev/null || true
  rm -rf "$DEST/$APP"
  cp -R "$APP" "$DEST/$APP"
  echo "Installée : $DEST/$APP"
fi

echo "OK : $APP"
