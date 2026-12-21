#!/bin/zsh
# Compile Murmure et assemble build/Murmure.app.
# Usage: scripts/bundle.sh [debug|release]   (défaut: release)
set -euo pipefail

cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
# APP=build/essai/Murmure.app scripts/bundle.sh: à côté de la version de tous les jours.
APP="${APP:-build/Murmure.app}"
# Assemblé à côté, puis mis en place seulement une fois signé: une signature ratée ne doit
# jamais laisser une app signée ad hoc à la place de la bonne (macOS retirerait alors
# Accessibilité et Micro au prochain lancement, même s'ils restent cochés dans Réglages).
STAGE="build/.Murmure-stage.app"
mkdir -p "$(dirname "$APP")"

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

rm -rf "$STAGE"
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources"
cp "$BIN" "$STAGE/Contents/MacOS/Murmure"
cp Resources/Info.plist "$STAGE/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$STAGE/Contents/Resources/"
# Langues de l'app (textes système comme la demande d'accès au micro): fr et en.
cp -R Resources/*.lproj "$STAGE/Contents/Resources/"

# Les licences de l'app et de ses composants accompagnent l'app, comme elles le demandent.
{
    cat LICENSE
    for dep in FluidAudio WhisperKit; do
        printf '\n\n===== %s =====\n\n' "$dep"
        find ".build/checkouts/$dep" -maxdepth 3 -type f \( -name 'LICENSE*' -o -name 'NOTICES*' -o -path '*/ThirdPartyLicenses/*' \) \
            -not -path '*/Examples/*' -not -path '*/Sources/*' -exec cat {} +
    done
} > "$STAGE/Contents/Resources/LICENCES.txt"

# Signature: l'identité « Murmure Dev » si elle existe dans le trousseau (permissions
# conservées d'un build à l'autre), sinon signature ad hoc (macOS redemande
# Accessibilité après chaque build).
IDENTITY="-"
if security find-identity -p codesigning 2>/dev/null | grep -q "Murmure Dev"; then
    IDENTITY="Murmure Dev"
fi
if ! codesign --force --sign "$IDENTITY" --identifier com.dumelix.murmure "$STAGE"; then
    rm -rf "$STAGE"
    echo "ÉCHEC: signature « $IDENTITY » refusée, $APP n'a pas été remplacée." >&2
    echo "Depuis une session sans fenêtre (Claude, SSH), le trousseau ne peut pas demander l'accès:" >&2
    echo "relancer scripts/bundle.sh dans l'app Terminal." >&2
    exit 1
fi
rm -rf "$APP"
mv "$STAGE" "$APP"
echo "OK: $APP (signature: $IDENTITY)"
