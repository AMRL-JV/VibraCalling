#!/bin/zsh
# Compila o Vibra.app e instala em ~/Applications (substituindo a versão anterior).
set -e
cd "$(dirname "$0")"

# Ícone: desenhado em código (App/Brand.swift) e empacotado em .icns.
swiftc -O -o build/gera-icone Tools/GeraIcone/main.swift App/Brand.swift
rm -rf build/icone
build/gera-icone build/icone >/dev/null
iconutil -c icns build/icone/AppIcon.iconset -o build/icone/AppIcon.icns

APP=build/Vibra.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -o "$APP/Contents/MacOS/Vibra" \
  Sources/Haptic.swift Sources/Touch.swift Sources/Watcher.swift App/*.swift
cp App/Info.plist "$APP/Contents/Info.plist"
cp build/icone/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Fontes da marca (SIL OFL 1.1, licenças junto): Space Grotesk e Inter.
mkdir -p "$APP/Contents/Resources/Fonts"
cp App/Fonts/*.ttf App/Fonts/OFL-*.txt "$APP/Contents/Resources/Fonts/"
codesign --force --sign - "$APP"

DEST="$HOME/Applications/Vibra.app"
mkdir -p "$HOME/Applications"
pkill -x Vibra 2>/dev/null && sleep 1 || true
rm -rf "$DEST"
cp -R "$APP" "$DEST"
# Avisa o Finder/Dock que o ícone mudou.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
touch "$DEST"
open "$DEST"
echo "instalado em $DEST"
