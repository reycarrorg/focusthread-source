#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="${0:A:h:h}"
DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}"
export DEVELOPER_DIR

cd "$PROJECT_ROOT"

xcodegen generate --spec project.yml
CORE_SCRATCH="$(mktemp -d /tmp/focusthread-core-tests.XXXXXX)"
APP_TEST_DERIVED="$(mktemp -d /tmp/focusthread-app-tests.XXXXXX)"
trap 'rm -rf "$CORE_SCRATCH" "$APP_TEST_DERIVED"' EXIT
swift test --package-path Packages/FocusCore --scratch-path "$CORE_SCRATCH"

plutil -lint Config/*.plist Config/*.entitlements Resources/PrivacyInfo.xcprivacy
jq empty Resources/App/Assets.xcassets/Contents.json
jq empty Resources/App/Assets.xcassets/AppIcon.appiconset/Contents.json

./scripts/audit-privacy.sh

xcodebuild \
  -project FocusThread.xcodeproj \
  -scheme FocusThread \
  -configuration Debug \
  -destination "platform=macOS,arch=arm64" \
  -derivedDataPath .derived \
  CODE_SIGNING_ALLOWED=NO \
  build

xcodebuild \
  -project FocusThread.xcodeproj \
  -scheme FocusThread \
  -configuration Debug \
  -destination "platform=macOS,arch=arm64" \
  -derivedDataPath "$APP_TEST_DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  test

echo "FocusThread validation passed."
