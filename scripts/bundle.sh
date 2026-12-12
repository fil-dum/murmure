#!/bin/zsh
# Compile Murmure et assemble build/Murmure.app.
# Usage: scripts/bundle.sh [debug|release]   (défaut: release)
set -euo pipefail

cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
APP="build/Murmure.app"

# Sans Xcode, le SDK macOS 27 ne compile pas SwiftUI (@State y est une macro dont le
# plugin n'est livré qu'avec Xcode). On compile alors avec les outils en ligne de commande
# contre leur SDK 26.5, même si xcode-select pointe encore vers un Xcode désinstallé.
SDK_FLAGS=()
if [ ! -d "$(xcode-select -p 2>/dev/null)" ] || ! xcode-select -p | grep -q "Xcode"; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
    SDK_FLAGS=(--sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk)
fi

swift build -c "$CONFIG" --product Murmure "${SDK_FLAGS[@]}"
BIN="$(swift build -c "$CONFIG" --show-bin-path "${SDK_FLAGS[@]}")/Murmure"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Murmure"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
# Langues de l'app (textes système comme la demande d'accès au micro): fr et en.
cp -R Resources/*.lproj "$APP/Contents/Resources/"

# Signature: l'identité « Murmure Dev » si elle existe dans le trousseau (permissions
# conservées d'un build à l'autre), sinon signature ad hoc (macOS redemande
# Accessibilité après chaque build).
IDENTITY="-"
if security find-identity -p codesigning 2>/dev/null | grep -q "Murmure Dev"; then
    IDENTITY="Murmure Dev"
fi
codesign --force --sign "$IDENTITY" --identifier com.dumelix.murmure "$APP"

echo "OK: $APP (signature: $IDENTITY)"
