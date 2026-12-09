#!/bin/zsh
# Compile, signe et notarise mSYNCH.app pour distribution. Ne jamais lancer sans accord explicite.
set -euo pipefail
cd "$(dirname "$0")"

./build_app.sh
NOTARIZE="/Volumes/OWC 6To/TAF/DEV/_TOOLS/notarize_app.sh"
if [ -x "$NOTARIZE" ]; then
  "$NOTARIZE" "mSYNCH.app"
else
  echo "Script de notarisation introuvable : $NOTARIZE" >&2
  exit 1
fi
