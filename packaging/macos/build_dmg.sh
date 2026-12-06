#!/usr/bin/env bash
# Gera um .dmg com o app e um atalho para /Applications (arrastar para instalar).
# Uso: packaging/macos/build_dmg.sh <versão>
set -euo pipefail

VERSION="${1:?informe a versão}"
APP="build/macos/Build/Products/Release/MoneyBuddy.app"
STAGE="build/dmg"
OUT="dist/MoneyBuddy-${VERSION}-macos.dmg"

rm -rf "$STAGE"
mkdir -p "$STAGE" dist
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "MoneyBuddy" -srcfolder "$STAGE" -ov -format UDZO "$OUT"
echo "Gerado $OUT"
