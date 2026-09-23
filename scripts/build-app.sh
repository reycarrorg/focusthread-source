#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="${0:A:h:h}"
DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}"
export DEVELOPER_DIR

cd "$PROJECT_ROOT"
xcodegen generate --spec project.yml

xcodebuild \
  -quiet \
  -project FocusThread.xcodeproj \
  -scheme FocusThread \
  -configuration Release \
  -destination "platform=macOS,arch=arm64" \
  -derivedDataPath .derived \
  CODE_SIGNING_ALLOWED=NO \
  build

SOURCE_APP="$PROJECT_ROOT/.derived/Build/Products/Release/FocusThread.app"
DIST_DIR="$PROJECT_ROOT/dist"
LEGACY_DIST_APP="$DIST_DIR/FocusThread.app"
PACKAGE_STAGE="$(mktemp -d /tmp/focusthread-package.XXXXXX)"
STAGED_APP="$PACKAGE_STAGE/FocusThread.app"
ZIP_VERIFY_DIR="$PACKAGE_STAGE/zip-verify"
DMG_CONTENTS="$PACKAGE_STAGE/dmg-contents"
DMG_MOUNT="$PACKAGE_STAGE/dmg-mount"
DMG_MOUNTED=0

cleanup() {
  if [[ "$DMG_MOUNTED" -eq 1 ]]; then
    hdiutil detach -quiet "$DMG_MOUNT" 2>/dev/null || true
  fi
  rm -rf "$PACKAGE_STAGE"
}
trap cleanup EXIT

mkdir -p "$DIST_DIR"
if [[ "$LEGACY_DIST_APP" != "$PROJECT_ROOT/dist/FocusThread.app" ]]; then
  echo "Refusing to remove an unexpected legacy distribution path." >&2
  exit 1
fi
rm -rf "$LEGACY_DIST_APP"
ditto --norsrc "$SOURCE_APP" "$STAGED_APP"
xattr -cr "$STAGED_APP"

if [[ -d "$STAGED_APP/Contents/PlugIns/FocusThreadWidgets.appex" ]]; then
  codesign --force --sign - --entitlements Config/FocusThreadWidgets.local.entitlements \
    "$STAGED_APP/Contents/PlugIns/FocusThreadWidgets.appex"
fi
if [[ -d "$STAGED_APP/Contents/PlugIns/FocusThreadShare.appex" ]]; then
  codesign --force --sign - --entitlements Config/FocusThreadShare.local.entitlements \
    "$STAGED_APP/Contents/PlugIns/FocusThreadShare.appex"
fi
codesign --force --sign - --options runtime --entitlements Config/FocusThread.local.entitlements "$STAGED_APP"

codesign --verify --deep --strict --verbose=2 "$STAGED_APP"
./scripts/audit-privacy.sh "$STAGED_APP"

ZIP_PATH="$DIST_DIR/FocusThread-macOS.zip"
DMG_PATH="$DIST_DIR/FocusThread.dmg"
STAGED_ZIP="$PACKAGE_STAGE/FocusThread-macOS.zip"
STAGED_DMG="$PACKAGE_STAGE/FocusThread.dmg"

ditto -c -k --norsrc --keepParent "$STAGED_APP" "$STAGED_ZIP"
mkdir -p "$ZIP_VERIFY_DIR"
ditto -x -k --norsrc "$STAGED_ZIP" "$ZIP_VERIFY_DIR"
codesign --verify --deep --strict --verbose=2 "$ZIP_VERIFY_DIR/FocusThread.app"

mkdir -p "$DMG_CONTENTS" "$DMG_MOUNT"
ditto --norsrc "$STAGED_APP" "$DMG_CONTENTS/FocusThread.app"
ln -s /Applications "$DMG_CONTENTS/Applications"
hdiutil create -quiet -volname "FocusThread" -srcfolder "$DMG_CONTENTS" -ov -format UDZO "$STAGED_DMG"
hdiutil verify -quiet "$STAGED_DMG"

rm -f "$DMG_PATH"
rm -f "$ZIP_PATH"
ditto --norsrc "$STAGED_ZIP" "$ZIP_PATH"
ditto --norsrc "$STAGED_DMG" "$DMG_PATH"

# Verify the actual delivered archives, not only the staging bundle.
rm -rf "$ZIP_VERIFY_DIR"
mkdir -p "$ZIP_VERIFY_DIR"
ditto -x -k --norsrc "$ZIP_PATH" "$ZIP_VERIFY_DIR"
codesign --verify --deep --strict --verbose=2 "$ZIP_VERIFY_DIR/FocusThread.app"

hdiutil attach -quiet -readonly -nobrowse -mountpoint "$DMG_MOUNT" "$DMG_PATH"
DMG_MOUNTED=1
codesign --verify --deep --strict --verbose=2 "$DMG_MOUNT/FocusThread.app"
./scripts/audit-privacy.sh "$DMG_MOUNT/FocusThread.app"
hdiutil detach -quiet "$DMG_MOUNT"
DMG_MOUNTED=0

(cd "$DIST_DIR" && shasum -a 256 "FocusThread-macOS.zip" "FocusThread.dmg" > "SHA256SUMS.txt")
echo "Built and post-package verified $ZIP_PATH and $DMG_PATH"
