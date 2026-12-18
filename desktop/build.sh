#!/bin/sh
# Compila in una cartella temporanea, salva il risultato in desktop/dist e butta via i file di compilazione.
# Uso: desktop/build.sh            (app per Mac)    |    desktop/build.sh <argomenti di cargo tauri build>
set -e
cd "$(dirname "$0")/src-tauri"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
[ $# -eq 0 ] && set -- --bundles app
CARGO_TARGET_DIR="$temp" cargo tauri build "$@"
rm -rf ../dist
mkdir ../dist
cp -R "$temp/release/bundle/." ../dist/
echo "Pronto in desktop/dist"
