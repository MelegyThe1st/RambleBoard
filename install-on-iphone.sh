#!/usr/bin/env bash
set -euo pipefail

# RambleBoard — One-Command macOS -> USB iPhone Installer
# Run this on your Mac after connecting your iPhone via USB.

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_FILE="$PROJECT_DIR/RambleBoard.xcodeproj"
SCHEME="RambleBoard"
DERIVED_DATA="$PROJECT_DIR/.build"

echo "=== RambleBoard iPhone Installer ==="

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "Error: Xcode Command Line Tools not found. Install Xcode from the Mac App Store first."
  exit 1
fi

echo "1) Checking USB-connected iPhones..."
DEVICES_JSON="$(mktemp)"
trap 'rm -f "$DEVICES_JSON"' EXIT

if xcrun devicectl list devices --json-output "$DEVICES_JSON" >/dev/null 2>&1; then
  DEVICE_INFO="$(python3 - "$DEVICES_JSON" <<'PY'
import json, sys
with open(sys.argv[1]) as f:
    data = json.load(f)
for dev in data.get("result", {}).get("devices", []):
    hw = dev.get("hardwareProperties", {})
    props = dev.get("deviceProperties", {})
    conn = dev.get("connectionProperties", {})
    if hw.get("platform") == "iOS" and conn.get("transportType") in ("wired", "localNetwork"):
        udid = hw.get("udid") or dev.get("identifier")
        dev_id = dev.get("identifier")
        name = props.get("name", "iPhone")
        print(f"{dev_id}|{udid}|{name}")
        break
PY
)"
else
  DEVICE_INFO=""
fi

if [[ -z "$DEVICE_INFO" ]]; then
  echo "No connected iPhone detected."
  echo "Make sure your iPhone is plugged in via USB, unlocked, and you tapped 'Trust This Computer'."
  echo "Also enable Settings -> Privacy & Security -> Developer Mode on your iPhone."
  exit 1
fi

IFS='|' read -r DEVICE_ID DEVICE_UDID DEVICE_NAME <<< "$DEVICE_INFO"
echo "   Found: $DEVICE_NAME (UDID: $DEVICE_UDID)"

# Optional: let user pass TEAM_ID and BUNDLE_PREFIX as env vars, or auto-detect from Keychain
TEAM_ID="${DEVELOPMENT_TEAM:-}"
if [[ -z "$TEAM_ID" ]]; then
  TEAM_ID="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*(\([A-Z0-9]\{10\}\)).*/\1/p' | head -n 1 || true)"
fi

if [[ -z "$TEAM_ID" ]]; then
  echo ""
  echo "Could not auto-detect an Apple Development Team ID from your Mac Keychain."
  echo "Opening RambleBoard.xcodeproj in Xcode so you can pick your Apple ID Team once:"
  echo "  -> Select RambleBoard project -> Signing & Capabilities -> Team (for BOTH targets) -> Press Cmd+R"
  open "$PROJECT_FILE"
  exit 0
fi

BUNDLE_PREFIX="${BUNDLE_ID_PREFIX:-com.rambleboard.$(echo "$TEAM_ID" | tr '[:upper:]' '[:lower:]')}"
APP_GROUP="group.${BUNDLE_PREFIX}.rambleboard"

echo "2) Building RambleBoard for $DEVICE_NAME (Team: $TEAM_ID, Bundle prefix: $BUNDLE_PREFIX)..."
BUILD_ARGS=(
  -project "$PROJECT_FILE"
  -scheme "$SCHEME"
  -configuration Debug
  -destination "id=$DEVICE_UDID"
  -derivedDataPath "$DERIVED_DATA"
  -allowProvisioningUpdates
  "DEVELOPMENT_TEAM=$TEAM_ID"
  "BUNDLE_ID_PREFIX=$BUNDLE_PREFIX"
  "APP_GROUP_ID=$APP_GROUP"
)

if ! xcodebuild "${BUILD_ARGS[@]}" build; then
  echo ""
  echo "Build failed — this usually happens on a free Personal Team Apple ID because App Groups require a paid Apple Developer account."
  echo "Retrying automatically in Personal Team mode (Quick Record Handoff, without App Groups)..."

  # Strip entitlements temporarily for Personal Team build
  xcodebuild "${BUILD_ARGS[@]}" \
    CODE_SIGN_ENTITLEMENTS="" \
    build
fi

APP_PATH="$DERIVED_DATA/Build/Products/Debug-iphoneos/RambleBoard.app"
if [[ ! -d "$APP_PATH" ]]; then
  echo "Error: Built app not found at $APP_PATH"
  exit 1
fi

echo "3) Installing RambleBoard.app onto $DEVICE_NAME..."
xcrun devicectl device install app --device "$DEVICE_ID" "$APP_PATH"

echo ""
echo "Installed RambleBoard on $DEVICE_NAME!"
echo "Next steps on your iPhone:"
echo "  1. If prompted, trust your developer certificate in Settings -> General -> VPN & Device Management."
echo "  2. Open RambleBoard -> Settings -> paste your Gemini API key -> tap 'Test Gemini Connection'."
echo "  3. Enable keyboard: Settings -> General -> Keyboard -> Keyboards -> Add New Keyboard -> RambleBoard -> Allow Full Access ON."
