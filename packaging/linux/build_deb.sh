#!/usr/bin/env bash
# Empacota o build Linux do Flutter como .deb.
# Uso: packaging/linux/build_deb.sh <versão>
set -euo pipefail

VERSION="${1:?informe a versão}"
ARCH="amd64"
PKG="moneybuddy"
BUNDLE="build/linux/x64/release/bundle"
ROOT="build/deb/${PKG}_${VERSION}_${ARCH}"

rm -rf "$ROOT"
mkdir -p "$ROOT/DEBIAN" "$ROOT/opt/$PKG" "$ROOT/usr/bin" \
  "$ROOT/usr/share/applications" "$ROOT/usr/share/pixmaps"

cp -r "$BUNDLE"/. "$ROOT/opt/$PKG/"
ln -s "/opt/$PKG/moneybuddy" "$ROOT/usr/bin/moneybuddy"
cp assets/icon/icon.png "$ROOT/usr/share/pixmaps/moneybuddy.png"

cat > "$ROOT/usr/share/applications/moneybuddy.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=MoneyBuddy
Comment=Controle de finanças pessoais
Exec=/opt/$PKG/moneybuddy
Icon=moneybuddy
Terminal=false
Categories=Office;Finance;
StartupWMClass=moneybuddy
DESKTOP

SIZE_KB=$(du -sk "$ROOT/opt" | cut -f1)
cat > "$ROOT/DEBIAN/control" <<CONTROL
Package: $PKG
Version: $VERSION
Section: misc
Priority: optional
Architecture: $ARCH
Depends: libgtk-3-0
Installed-Size: $SIZE_KB
Maintainer: MoneyBuddy <https://github.com/imgodes/MoneyBuddy>
Homepage: https://github.com/imgodes/MoneyBuddy
Description: MoneyBuddy - controle de finanças pessoais
 Orçamento x real, parcelas, faturas de cartão, dívidas,
 investimentos e projeções para o futuro.
CONTROL

mkdir -p dist
dpkg-deb --build --root-owner-group "$ROOT" "dist/${PKG}_${VERSION}_${ARCH}.deb"
echo "Gerado dist/${PKG}_${VERSION}_${ARCH}.deb"
