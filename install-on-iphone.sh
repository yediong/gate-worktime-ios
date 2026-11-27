#!/bin/bash
# macOS Bash 3.2 compatible. Never sources config or uninstalls an app.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
CONFIG="$ROOT/.local-install.env"
HELPER="$ROOT/scripts/install_support.py"
TEAM=""; BUNDLE=""; DEVICE=""; CHECK=0
usage() {
  cat <<'EOF'
Usage: ./install-on-iphone.sh [--team TEAM_ID] [--bundle-id BUNDLE_ID] [--device UDID] [--check]

First installation (your own development team and unique bundle ID):
  ./install-on-iphone.sh --team YOURTEAMID --bundle-id com.yourname.gateworktime --check
  ./install-on-iphone.sh --team YOURTEAMID --bundle-id com.yourname.gateworktime
Renew/update on the same phone: ./install-on-iphone.sh

Options:
  --team ID          Apple development Team ID (10 uppercase letters/digits).
  --bundle-id ID     Your stable app ID; keep unchanged to retain the app container.
  --device UDID     Select iPhone explicitly; otherwise saved device, or exactly
                    one connected iPhone is auto-selected. Multiple need a choice.
  --check           Read-only preflight; no tests/build/install/config write.
  --help            Show this help.

Arguments fill/override .local-install.env; environment variables are ignored.
Saved team/bundle changes are rejected to protect renewal; use a separate clone
for a deliberately separate app. Installation preflight saves TEAM_ID/BUNDLE_ID/
DEVICE_ID locally. No password/token is saved. Outputs/logs stay in .build/.
Prerequisites: macOS, full Xcode 15+ / iOS SDK 17+ / devicectl, Python 3.8+;
iPhone iOS 17+, unlocked/paired, Developer Mode; own Apple account in Xcode.
First launch may require Settings > General > VPN & Device Management > Trust.
The script never deletes an existing app. Renew expired signing with the SAME
team/bundle instead of uninstalling. Export your records before updating.
EOF
}
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
need_value() { [ "$#" -ge 2 ] && [ -n "$2" ] && [[ "$2" != --* ]] || fail "$1 requires a value"; }
while [ "$#" -gt 0 ]; do
  case "$1" in
    --help|-h) usage; exit 0 ;;
    --check) CHECK=1; shift ;;
    --team) need_value "$@"; TEAM="$2"; shift 2 ;;
    --bundle-id) need_value "$@"; BUNDLE="$2"; shift 2 ;;
    --device) need_value "$@"; DEVICE="$2"; shift 2 ;;
    *) fail "Unknown argument: $1 (see --help)" ;;
  esac
done
[ "$(uname -s)" = Darwin ] || fail 'macOS with full Xcode is required.'
for tool in python3 xcodebuild xcode-select xcrun codesign security; do
  command -v "$tool" >/dev/null 2>&1 || fail "Missing tool: $tool"
done
python3 -c 'import sys; assert sys.version_info >= (3, 8), "Python 3.8+ required"'
DEVELOPER_DIR_SELECTED="$(xcode-select -p)"
case "$DEVELOPER_DIR_SELECTED" in *CommandLineTools*) fail 'Select full Xcode in Xcode > Settings > Locations > Command Line Tools.';; esac
XCODE_VERSION="$(xcodebuild -version | sed -n 's/^Xcode //p' | head -1)"
SDK_VERSION="$(xcrun --sdk iphoneos --show-sdk-version)"
python3 "$HELPER" versions "$XCODE_VERSION" "$SDK_VERSION"
xcrun --find devicectl >/dev/null
xcrun --find swiftc >/dev/null
# Inert KEY=value data only; never shell-evaluate config.
SAVED_TEAM=""; SAVED_BUNDLE=""; SAVED_DEVICE=""
CONFIG_VALUES="$(python3 "$HELPER" config "$CONFIG")"
while IFS='=' read -r key value; do
  case "$key" in
    TEAM_ID) SAVED_TEAM="$value" ;;
    BUNDLE_ID) SAVED_BUNDLE="$value" ;;
    DEVICE_ID) SAVED_DEVICE="$value" ;;
  esac
done <<< "$CONFIG_VALUES"
TEAM="${TEAM:-$SAVED_TEAM}"; BUNDLE="${BUNDLE:-$SAVED_BUNDLE}"; DEVICE="${DEVICE:-$SAVED_DEVICE}"
if [ -z "$TEAM" ] || [ -z "$BUNDLE" ]; then
  fail 'First run requires --team YOURTEAMID --bundle-id com.yourname.gateworktime; use your own Xcode account. See --help.'
fi
python3 "$HELPER" validate "$TEAM" "$BUNDLE" "$DEVICE"
if { [ -n "$SAVED_TEAM" ] && [ "$TEAM" != "$SAVED_TEAM" ]; } || { [ -n "$SAVED_BUNDLE" ] && [ "$BUNDLE" != "$SAVED_BUNDLE" ]; }; then
  fail 'Team/bundle differs from saved identity. Keep .local-install.env for renewal. For a separate new app, use another clone and export old records first.'
fi
TMP="$(mktemp -d "${TMPDIR:-/tmp}/gateworktime-preflight.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
xcrun devicectl list devices --json-output "$TMP/devices.json" >"$TMP/devices.log" 2>&1 || { cat "$TMP/devices.log" >&2; fail 'Device discovery failed. Unlock/connect/pair the iPhone in Xcode first.'; }
DEVICE="$(python3 "$HELPER" device "$TMP/devices.json" "$DEVICE")"
printf 'Selected: team=%s bundle=%s device=%s\n' "$TEAM" "$BUNDLE" "$DEVICE"
if [ "$CHECK" -eq 1 ]; then
  printf 'CHECK PASS: tools, configuration and selected iPhone ready; no build/install/config write performed\n'
  exit 0
fi
mkdir -p "$ROOT/.build/install"
python3 "$HELPER" save "$CONFIG" "$TEAM" "$BUNDLE" "$DEVICE"
"$ROOT/run-tests.sh"
"$ROOT/run-store-tests.sh"
BUILD="$ROOT/.build/iphone"
LOG="$ROOT/.build/install"
xcodebuild -project "$ROOT/GateWorktimeIOS.xcodeproj" -scheme GateWorktimeIOS \
  -configuration Debug -destination "id=$DEVICE" -derivedDataPath "$BUILD" \
  DEVELOPMENT_TEAM="$TEAM" PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE" \
  CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY='Apple Development' \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration build 2>&1 | tee "$LOG/build.log"
APP="$BUILD/Build/Products/Debug-iphoneos/GateWorktimeIOS.app"
[ -d "$APP" ] || fail "Build produced no app: $APP"
codesign --verify --deep --strict "$APP" 2>&1 | tee "$LOG/codesign-verify.log"
codesign -d --verbose=4 "$APP" >"$LOG/codesign-details.txt" 2>&1
codesign -d --entitlements - --xml "$APP" >"$LOG/signed-entitlements.plist" 2>"$LOG/entitlements.log"
security cms -D -i "$APP/embedded.mobileprovision" -o "$LOG/profile.plist"
python3 "$HELPER" profile "$APP/Info.plist" "$LOG/profile.plist" "$LOG/signed-entitlements.plist" "$LOG/codesign-details.txt" "$TEAM" "$BUNDLE" "$DEVICE"
xcrun devicectl device install app --device "$DEVICE" "$APP" \
  --json-output "$LOG/install.json" 2>&1 | tee "$LOG/install.log"
xcrun devicectl device process launch --device "$DEVICE" --terminate-existing "$BUNDLE" \
  --json-output "$LOG/launch.json" 2>&1 | tee "$LOG/launch.log"
printf 'INSTALL PASS: built with your team, verified, installed and launch requested; existing app was not uninstalled\n'
printf 'Local identity saved: %s\n' "$CONFIG"
