#!/bin/bash
# Compila Installia.app per Mac Apple Silicon e Intel, nella cartella build.
# Opzioni: --run la avvia.
set -euo pipefail
cd "$(dirname "$0")/.."

out="$HOME/Library/Caches/Installia-build"
binaries=()
for arch in arm64 x86_64; do
    options=(-c release --product Installia --triple "$arch-apple-macosx13.0" --scratch-path "$out/$arch")
    swift build "${options[@]}"
    binaries+=("$(swift build "${options[@]}" --show-bin-path)/Installia")
done

app="$out/Installia.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create -output "$app/Contents/MacOS/Installia" "${binaries[@]}"
cat scripts/Info.plist > "$app/Contents/Info.plist"
for file in AppIcon.icns Fonts/inter.woff2 Fonts/inter-LICENSE.txt; do
    # Senza attributi del Finder, che impedirebbero la firma.
    cat "Resources/$file" > "$app/Contents/Resources/$(basename "$file")"
done
mkdir -p "$app/Contents/Resources/Suite"
for file in Resources/Suite/*; do cat "$file" > "$app/Contents/Resources/Suite/$(basename "$file")"; done
codesign --force --sign - "$app"
mkdir -p build
rm -rf build/Installia.app
ditto --norsrc --noextattr "$app" build/Installia.app
echo "Creata: build/Installia.app"

if [[ "${1:-}" == "--run" ]]; then open "$app"; fi
