#!/bin/zsh
# Lance les tests de Murmure.
# Sans Xcode, « swift test » seul ne trouve pas le plugin de macros de Swift Testing; compiler
# les tests d'abord, puis les lancer sans recompiler, fonctionne.
set -euo pipefail

cd "$(dirname "$0")/.."
SDK_FLAGS=()
PLUGIN_FLAGS=()
if [ ! -d "$(xcode-select -p 2>/dev/null)" ] || ! xcode-select -p | grep -q "Xcode"; then
    export DEVELOPER_DIR=/Library/Developer/CommandLineTools
    SDK_FLAGS=(--sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk)
    # Le plugin des macros de Swift Testing (#expect, @Test) n'est pas trouvé tout seul.
    PLUGIN_FLAGS=(-Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing)
fi

swift build --build-tests "${SDK_FLAGS[@]}" "${PLUGIN_FLAGS[@]}"
swift test --skip-build "${SDK_FLAGS[@]}"
