#!/bin/zsh
set -eu
cd "${0:A:h}"

app="$PWD/.build/Sinnoh Studio.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
binary="$app/Contents/MacOS/SinnohStudio"
if [[ "${1:-}" == "--universal" ]]; then
    # Build the public download without embedding the build machine's files or paths.
    work="$(mktemp -d -t studio-universal)"
    trap 'rm -rf "$work"' EXIT
    for cpu in arm64 x86_64; do
        xcrun swiftc -parse-as-library -swift-version 5 -O -gnone -j 6 \
            -target "$cpu-apple-macosx14.0" -file-prefix-map "$PWD=." \
            Sources/Standalone.swift Sources/Studio/*.swift -o "$work/$cpu" -module-name SinnohStudio
    done
    xcrun lipo -create "$work/arm64" "$work/x86_64" -output "$binary"
    xcrun lipo "$binary" -verify_arch arm64 x86_64
else
    swift build -c release
    product="$(swift build -c release --show-bin-path)"
    cp "$product/SinnohStudio" "$binary"
fi
cp Info.plist "$app/Contents/"
cp examples/index_game.py "$app/Contents/Resources/"
cp LICENSE Studio.icns "$app/Contents/Resources/"
codesign --force --sign "${SINNOH_CODESIGN_IDENTITY:--}" "$app"
codesign --verify --strict --all-architectures "$app"
echo "Built $app"
if [[ "${1:-}" != "--build-only" && "${1:-}" != "--universal" ]]; then
    open "$app"
fi
