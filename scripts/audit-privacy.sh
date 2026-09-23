#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="${0:A:h:h}"
cd "$PROJECT_ROOT"

if rg -n "com\.apple\.security\.network\.(client|server)" Config Sources Packages project.yml; then
  echo "Privacy audit failed: the offline product declares a network entitlement." >&2
  exit 1
fi

if rg -n -i "firebase|sentry|amplitude|mixpanel|segment\.io|appcenter|telemetrydeck" \
  Sources Packages project.yml Config 2>/dev/null; then
  echo "Privacy audit failed: a known telemetry dependency or endpoint name was found." >&2
  exit 1
fi

if rg -n "URLSession|NWConnection|CFStreamCreatePairWithSocketToHost" Sources Packages 2>/dev/null; then
  echo "Privacy audit failed: direct networking code was found in an offline target." >&2
  exit 1
fi

APP_PATH="${1:-}"
if [[ -n "$APP_PATH" ]]; then
  if [[ ! -d "$APP_PATH" ]]; then
    echo "Privacy audit failed: app not found at $APP_PATH" >&2
    exit 1
  fi
  ENTITLEMENTS_FILE="$(mktemp)"
  trap 'rm -f "$ENTITLEMENTS_FILE"' EXIT
  AUDIT_TARGETS=("$APP_PATH" "$APP_PATH"/Contents/PlugIns/*.appex(N))
  SHARED_GROUP_COUNT=0
  for AUDIT_TARGET in "${AUDIT_TARGETS[@]}"; do
    codesign -d --entitlements :- "$AUDIT_TARGET" >"$ENTITLEMENTS_FILE" 2>/dev/null || true
    if rg "com\.apple\.security\.network\.(client|server)" "$ENTITLEMENTS_FILE"; then
      echo "Privacy audit failed: $AUDIT_TARGET declares network access." >&2
      exit 1
    fi
    if ! rg -q --fixed-strings "com.apple.security.app-sandbox" "$ENTITLEMENTS_FILE"; then
      echo "Privacy audit failed: $AUDIT_TARGET is not sandboxed." >&2
      exit 1
    fi
    if rg -q --fixed-strings "group.com.bigsby.FocusThread" "$ENTITLEMENTS_FILE"; then
      SHARED_GROUP_COUNT=$((SHARED_GROUP_COUNT + 1))
    fi
  done
  if [[ ! -f "$APP_PATH/Contents/Resources/PrivacyInfo.xcprivacy" ]]; then
    echo "Privacy audit failed: packaged privacy manifest is missing." >&2
    exit 1
  fi
  if [[ "$SHARED_GROUP_COUNT" -eq 0 ]]; then
    echo "Privacy audit note: local package uses private sandbox storage; provisioned cross-process features require the project App Group."
  fi
fi

echo "Privacy audit passed: no network entitlement or telemetry dependency detected."
