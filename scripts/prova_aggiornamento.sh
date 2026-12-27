#!/bin/bash
# Apre una copia di Installia con un numero di versione vecchio, preme «Aggiorna e riavvia»
# e controlla che al suo posto arrivi l'ultima versione pubblicata. Richiede scripts/build.sh.
set -euo pipefail
cd "$(dirname "$0")/.."

work="$(mktemp -d)"
app="$work/Installia.app"
ditto build/Installia.app "$app"
version() { /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$app/Contents/Info.plist"; }
/usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString 0.1" "$app/Contents/Info.plist"
codesign --force --sign - "$app"
osascript -e 'tell application id "com.theangel73.installia" to quit' || true
sleep 2
defaults delete com.theangel73.installia AggiornamentiUltimoControllo 2>/dev/null || true
open "$app"
for _ in $(seq 1 30); do
    sleep 2
    if osascript -e 'tell application "System Events" to tell process "Installia" to click button "Aggiorna e riavvia" of window 1' 2>/tmp/errore; then break; fi
done
cat /tmp/errore || true
for _ in $(seq 1 30); do
    [[ -d "$app" && "$(version)" != 0.1 ]] && break
    sleep 2
done
cat "$HOME/Library/Logs/Installia/Installia.log" || true
echo "Versione dopo l'aggiornamento: $(version)"
[[ "$(version)" != 0.1 ]]
codesign --verify --deep --strict "$app"
sleep 3
pgrep -fl "$app"
