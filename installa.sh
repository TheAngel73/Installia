#!/bin/bash
# Scarica l'ultima versione di Installia, la mette in Applicazioni e la apre.
set -euo pipefail

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
echo "Scarico Installia…"
curl -fsSL https://github.com/TheAngel73/Installia/releases/latest/download/Installia.zip -o "$work/Installia.zip"
ditto -x -k "$work/Installia.zip" "$work"
codesign --verify "$work/Installia.app"

folder=/Applications
[[ -w "$folder" ]] || { folder="$HOME/Applications"; mkdir -p "$folder"; }
if pgrep -xq Installia; then
    osascript -e 'tell application id "com.theangel73.installia" to quit' >/dev/null 2>&1 || true
    sleep 2
    if pgrep -xq Installia; then echo "Chiudi Installia e riprova."; exit 1; fi
fi
rm -rf "$folder/Installia.app"
ditto "$work/Installia.app" "$folder/Installia.app"
open "$folder/Installia.app"
echo "Fatto: Installia è in $folder."
