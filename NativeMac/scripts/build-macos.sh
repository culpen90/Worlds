#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO_ROOT="$(cd "$ROOT/.." && pwd)"
CONFIGURATION="${CONFIGURATION:-release}"
APP_NAME="Worlds"
APP="$ROOT/dist/$APP_NAME.app"
CONTENTS="$APP/Contents"

cd "$ROOT"
swift build --configuration "$CONFIGURATION" --product Worlds
BIN_DIR="$(swift build --configuration "$CONFIGURATION" --show-bin-path)"
EXECUTABLE="$BIN_DIR/Worlds"

# Ship a Universal 2 app when the local SDK can cross-compile the second Mac
# architecture. Set UNIVERSAL=0 for a faster host-only development build.
if [[ "${UNIVERSAL:-1}" != "0" ]]; then
    HOST_ARCH="$(uname -m)"
    if [[ "$HOST_ARCH" == "arm64" ]]; then
        OTHER_TRIPLE="x86_64-apple-macosx14.0"
    else
        OTHER_TRIPLE="arm64-apple-macosx14.0"
    fi

    swift build \
        --configuration "$CONFIGURATION" \
        --triple "$OTHER_TRIPLE" \
        --product Worlds
    OTHER_BIN_DIR="$(swift build \
        --configuration "$CONFIGURATION" \
        --triple "$OTHER_TRIPLE" \
        --show-bin-path)"
fi

rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
if [[ -n "${OTHER_BIN_DIR:-}" ]]; then
    lipo -create "$EXECUTABLE" "$OTHER_BIN_DIR/Worlds" -output "$CONTENTS/MacOS/Worlds"
else
    cp "$EXECUTABLE" "$CONTENTS/MacOS/Worlds"
fi

while IFS= read -r bundle; do
    cp -R "$bundle" "$CONTENTS/Resources/"
done < <(find "$BIN_DIR" -maxdepth 1 -type d -name '*.bundle' -print)

cp "$REPO_ROOT/LICENSE" "$CONTENTS/Resources/LICENSE.txt"
cp "$REPO_ROOT/readme.md" "$CONTENTS/Resources/Legacy-Readme.md"

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>Worlds</string>
    <key>CFBundleExecutable</key>
    <string>Worlds</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.zematus.worlds.native</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Worlds</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.3.4</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleIconFile</key>
    <string>Worlds</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.simulation-games</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    <key>UTExportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeConformsTo</key>
            <array><string>public.json</string></array>
            <key>UTTypeDescription</key>
            <string>Worlds Native Save</string>
            <key>UTTypeIdentifier</key>
            <string>io.github.zematus.worlds.save</string>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key>
                <array><string>worlds</string></array>
                <key>public.mime-type</key>
                <string>application/vnd.worlds.save+json</string>
            </dict>
        </dict>
    </array>
</dict>
</plist>
PLIST

ICON_SOURCE="$REPO_ROOT/Assets/Sprites/icon.png"
if [[ -f "$ICON_SOURCE" ]] && command -v iconutil >/dev/null 2>&1; then
    ICONSET="$(mktemp -d)/Worlds.iconset"
    mkdir -p "$ICONSET"
    for size in 16 32 128 256 512; do
        sips -z "$size" "$size" "$ICON_SOURCE" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
        double=$((size * 2))
        sips -z "$double" "$double" "$ICON_SOURCE" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$CONTENTS/Resources/Worlds.icns"
    rm -rf "$(dirname "$ICONSET")"
fi

codesign --force --deep --sign - "$APP"
echo "$APP"
