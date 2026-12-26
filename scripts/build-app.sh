#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="${0:A:h:h}"
if [[ -z "${DEVELOPER_DIR:-}" ]]; then
  if [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
  else
    DEVELOPER_DIR="/Applications/Xcode-beta.app/Contents/Developer"
  fi
fi
export DEVELOPER_DIR

SOURCE_STAGE="$(mktemp -d /tmp/focusthread-source.XXXXXX)"
DERIVED_STAGE="$(mktemp -d /tmp/focusthread-derived.XXXXXX)"
PACKAGE_STAGE="$(mktemp -d /tmp/focusthread-package.XXXXXX)"
DMG_MOUNTED=0
DMG_MOUNT="$PACKAGE_STAGE/dmg-mount"
DIST_DIR="$PROJECT_ROOT/dist"
INCOMING=""
cleanup() {
  if [[ "$DMG_MOUNTED" -eq 1 ]]; then
    hdiutil detach -quiet "$DMG_MOUNT" 2>/dev/null || true
  fi
  if [[ -n "$INCOMING" ]]; then
    rm -rf "$INCOMING"
  fi
  rm -rf "$SOURCE_STAGE" "$DERIVED_STAGE" "$PACKAGE_STAGE"
}
trap cleanup EXIT

# Build from a local temporary copy: File Provider metadata can make asset
# catalogs unreadable even when xcodebuild otherwise reports success.
rsync -a \
  --exclude='.git/' \
  --exclude='.derived/' \
  --exclude='.core-scratch/' \
  --exclude='dist/' \
  "$PROJECT_ROOT/" "$SOURCE_STAGE/"
xattr -cr "$SOURCE_STAGE"
cd "$SOURCE_STAGE"
if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate --spec project.yml
else
  echo "Using checked-in FocusThread.xcodeproj (xcodegen not found)"
fi

xcodebuild \
  -quiet \
  -project FocusThread.xcodeproj \
  -scheme FocusThread \
  -configuration Release \
  -destination "platform=macOS,arch=arm64" \
  -derivedDataPath "$DERIVED_STAGE" \
  CODE_SIGNING_ALLOWED=NO \
  build

SOURCE_APP="$DERIVED_STAGE/Build/Products/Release/FocusThread.app"
for required_asset in \
  "$SOURCE_APP/Contents/Resources/Assets.car" \
  "$SOURCE_APP/Contents/Resources/AppIcon.icns" \
  "$SOURCE_APP/Contents/Resources/PrivacyInfo.xcprivacy"; do
  if [[ ! -f "$required_asset" ]]; then
    echo "Release app is missing required asset: $required_asset" >&2
    exit 1
  fi
done
STAGED_APP="$PACKAGE_STAGE/FocusThread.app"
ZIP_VERIFY_DIR="$PACKAGE_STAGE/zip-verify"
DMG_CONTENTS="$PACKAGE_STAGE/dmg-contents"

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
"$SOURCE_STAGE/scripts/audit-privacy.sh" "$STAGED_APP"

STAGED_ZIP="$PACKAGE_STAGE/FocusThread-macOS.zip"
STAGED_DMG="$PACKAGE_STAGE/FocusThread.dmg"

ditto -c -k --norsrc --keepParent "$STAGED_APP" "$STAGED_ZIP"
mkdir -p "$ZIP_VERIFY_DIR"
ditto -x -k --norsrc "$STAGED_ZIP" "$ZIP_VERIFY_DIR"
codesign --verify --deep --strict --verbose=2 "$ZIP_VERIFY_DIR/FocusThread.app"
"$SOURCE_STAGE/scripts/audit-privacy.sh" "$ZIP_VERIFY_DIR/FocusThread.app"

if [[ "${SKIP_DMG:-0}" -ne 1 ]]; then
  mkdir -p "$DMG_CONTENTS" "$DMG_MOUNT"
  ditto --norsrc "$STAGED_APP" "$DMG_CONTENTS/FocusThread.app"
  ln -s /Applications "$DMG_CONTENTS/Applications"
  hdiutil create -quiet -volname "FocusThread" -srcfolder "$DMG_CONTENTS" -ov -format UDZO "$STAGED_DMG"
  hdiutil verify -quiet "$STAGED_DMG"
fi

# Keep the last good release intact until the copied archives pass verification.
if [[ -L "$DIST_DIR" ]]; then
  echo "Refusing a symlinked distribution directory." >&2
  exit 1
fi
mkdir -p "$DIST_DIR"
INCOMING="$(mktemp -d "$DIST_DIR/.incoming.XXXXXX")"
ZIP_PATH="$INCOMING/FocusThread-macOS.zip"
DMG_PATH="$INCOMING/FocusThread.dmg"
ditto --norsrc "$STAGED_ZIP" "$ZIP_PATH"
if [[ "${SKIP_DMG:-0}" -ne 1 ]]; then
  ditto --norsrc "$STAGED_DMG" "$DMG_PATH"
fi

# Verify the actual delivered archives, not only the staging bundle.
rm -rf "$ZIP_VERIFY_DIR"
mkdir -p "$ZIP_VERIFY_DIR"
ditto -x -k --norsrc "$ZIP_PATH" "$ZIP_VERIFY_DIR"
codesign --verify --deep --strict --verbose=2 "$ZIP_VERIFY_DIR/FocusThread.app"
"$SOURCE_STAGE/scripts/audit-privacy.sh" "$ZIP_VERIFY_DIR/FocusThread.app"

if [[ "${SKIP_DMG:-0}" -ne 1 ]]; then
  hdiutil attach -quiet -readonly -nobrowse -mountpoint "$DMG_MOUNT" "$DMG_PATH"
  DMG_MOUNTED=1
  codesign --verify --deep --strict --verbose=2 "$DMG_MOUNT/FocusThread.app"
  "$SOURCE_STAGE/scripts/audit-privacy.sh" "$DMG_MOUNT/FocusThread.app"
  hdiutil detach -quiet "$DMG_MOUNT"
  DMG_MOUNTED=0
fi

zsh "$SOURCE_STAGE/scripts/publish-package.zsh" "$DIST_DIR" "$INCOMING"
