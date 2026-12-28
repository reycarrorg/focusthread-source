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

cd "$PROJECT_ROOT"

if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate --spec project.yml
else
  echo "Using checked-in FocusThread.xcodeproj (xcodegen not found)"
fi

CORE_SCRATCH="$(mktemp -d /tmp/focusthread-core-tests.XXXXXX)"
APP_TEST_DERIVED="$(mktemp -d /tmp/focusthread-app-tests.XXXXXX)"
trap 'rm -rf "$CORE_SCRATCH" "$APP_TEST_DERIVED"' EXIT
TMPDIR=/tmp CLANG_MODULE_CACHE_PATH=/tmp/ModuleCache swift test --disable-sandbox --package-path Packages/FocusCore --scratch-path "$CORE_SCRATCH"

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
