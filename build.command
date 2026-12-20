#!/bin/zsh
set -eu
cd "${0:A:h}"

swift build -c release
product="$(swift build -c release --show-bin-path)"
app="$PWD/.build/Sinnoh Studio.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp examples/index_game.py "$app/Contents/Resources/"
cp LICENSE Studio.icns "$app/Contents/Resources/"
cp "$product/SinnohStudio" "$app/Contents/MacOS/"
codesign --force --sign "${SINNOH_CODESIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app"
if [[ "${1:-}" != "--build-only" ]]; then
    open "$app"
fi
