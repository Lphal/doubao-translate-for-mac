#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="豆包翻译"
APP_BUNDLE="$ROOT_DIR/dist/$APP_NAME.app"
CONFIGURATION="${1:-release}"

cd "$ROOT_DIR"
swift build -c "$CONFIGURATION" --product DoubaoTranslate

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$ROOT_DIR/.build/$CONFIGURATION/DoubaoTranslate" "$APP_BUNDLE/Contents/MacOS/DoubaoTranslate"
cp "$ROOT_DIR/Packaging/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

# SwiftPM 资源包（品牌图标等）
RESOURCE_BUNDLE="$ROOT_DIR/.build/$CONFIGURATION/DoubaoTranslate_DoubaoTranslate.bundle"
if [[ -d "$RESOURCE_BUNDLE" ]]; then
    cp -R "$RESOURCE_BUNDLE" "$APP_BUNDLE/Contents/Resources/"
fi

if [[ -f "$ROOT_DIR/Packaging/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Packaging/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
elif [[ -f "$ROOT_DIR/Packaging/AppIcon-source.png" ]]; then
    cp "$ROOT_DIR/Packaging/AppIcon-source.png" "$APP_BUNDLE/Contents/Resources/AppIcon.png"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIconFile AppIcon.png" "$APP_BUNDLE/Contents/Info.plist"
else
    /usr/libexec/PlistBuddy -c "Delete :CFBundleIconFile" "$APP_BUNDLE/Contents/Info.plist" >/dev/null 2>&1 || true
fi

codesign \
    --force \
    --deep \
    --sign - \
    --identifier com.local.doubaotranslate \
    --requirements '=designated => identifier "com.local.doubaotranslate"' \
    "$APP_BUNDLE"
echo "$APP_BUNDLE"
