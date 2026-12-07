#!/bin/bash
# resign_ipa.sh — resign IPA to appear as App Store install
# Usage: ./resign_ipa.sh <input.ipa> <cert_name> <provisioning_profile.mobileprovision> [output.ipa]
#
# Requirements:
# - Valid Apple Developer certificate in keychain ("Apple Development: ..." or "Apple Distribution: ...")
# - Provisioning profile matching the bundle ID
# - codesign, security, PlistBuddy, unzip, zip available

set -euo pipefail

INPUT_IPA="${1:-}"
CERT_NAME="${2:-}"
PROVISIONING_PROFILE="${3:-}"
OUTPUT_IPA="${4:-${INPUT_IPA%.ipa}_resigned.ipa}"

if [[ -z "$INPUT_IPA" || -z "$CERT_NAME" || -z "$PROVISIONING_PROFILE" ]]; then
    cat <<EOF
Usage: $0 <input.ipa> <cert_name> <provisioning_profile.mobileprovision> [output.ipa]

Arguments:
  input.ipa                    Path to the IPA to resign
  cert_name                    Exact certificate name from keychain (e.g. "Apple Distribution: Team Name (ABC123)")
  provisioning_profile         Path to .mobileprovision file
  output.ipa                   Optional output path (default: input_resigned.ipa)

Certificate must be in login keychain. Find with:
  security find-identity -v -p codesigning

Provisioning profile must match the app's bundle ID.
EOF
    exit 1
fi

if [[ ! -f "$INPUT_IPA" ]]; then
    echo "[!] Input IPA not found: $INPUT_IPA"
    exit 1
fi

if [[ ! -f "$PROVISIONING_PROFILE" ]]; then
    echo "[!] Provisioning profile not found: $PROVISIONING_PROFILE"
    exit 1
fi

# Verify certificate exists
if ! security find-identity -v -p codesigning | grep -q "$CERT_NAME"; then
    echo "[!] Certificate not found in keychain: $CERT_NAME"
    echo "Available certificates:"
    security find-identity -v -p codesigning
    exit 1
fi

WORKDIR=$(mktemp -d -t resign_XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

echo "[*] Working in: $WORKDIR"

# 1. Unzip IPA
echo "[*] Extracting IPA..."
unzip -q "$INPUT_IPA" -d "$WORKDIR"

# Find the .app bundle
APP_PATH=$(find "$WORKDIR/Payload" -name "*.app" -type d | head -1)
if [[ -z "$APP_PATH" ]]; then
    echo "[!] No .app bundle found in Payload"
    exit 1
fi
APP_NAME=$(basename "$APP_PATH")
BUNDLE_ID=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP_PATH/Info.plist")
echo "[*] App: $APP_NAME"
echo "[*] Bundle ID: $BUNDLE_ID"

# 2. Extract entitlements from provisioning profile
echo "[*] Extracting entitlements from provisioning profile..."
PROVISION_PLIST="$WORKDIR/provision.plist"
security cms -D -i "$PROVISIONING_PROFILE" > "$PROVISION_PLIST"

# Verify bundle ID matches
PROV_BUNDLE_ID=$(/usr/libexec/PlistBuddy -c "Print :Entitlements:application-identifier" "$PROVISION_PLIST" 2>/dev/null | sed 's/^[^.]*\.//')
if [[ "$PROV_BUNDLE_ID" != "$BUNDLE_ID" ]]; then
    echo "[!] Bundle ID mismatch!"
    echo "  App: $BUNDLE_ID"
    echo "  Profile: $PROV_BUNDLE_ID"
    echo "  Continue anyway? (y/N)"
    read -r confirm
    [[ "$confirm" != "y" && "$confirm" != "Y" ]] && exit 1
fi

# Extract entitlements
ENTITLEMENTS_PLIST="$WORKDIR/entitlements.plist"
/usr/libexec/PlistBuddy -x -c "Print :Entitlements" "$PROVISION_PLIST" > "$ENTITLEMENTS_PLIST"

# 3. Copy provisioning profile into app as embedded.mobileprovision
cp "$PROVISIONING_PROFILE" "$APP_PATH/embedded.mobileprovision"

# 4. Remove old code signature
echo "[*] Removing old signature..."
rm -rf "$APP_PATH/_CodeSignature"
rm -rf "$APP_PATH/CodeResources"

# 5. Resign all embedded frameworks/dylibs first (inside-out)
echo "[*] Resigning embedded frameworks..."
find "$APP_PATH" -name "*.framework" -type d | while read fw; do
    FW_NAME=$(basename "$fw")
    echo "  - $FW_NAME"
    # Resign framework binary
    FW_BIN="${fw}/${FW_NAME%.framework}"
    if [[ -f "$FW_BIN" ]]; then
        codesign --force --sign "$CERT_NAME" --timestamp=none --options runtime "$FW_BIN" 2>/dev/null || true
    fi
    # Resign framework directory
    codesign --force --sign "$CERT_NAME" --timestamp=none --options runtime "$fw" 2>/dev/null || true
done

# Resign any dylibs
find "$APP_PATH" -name "*.dylib" -type f | while read dylib; do
    echo "  - $(basename "$dylib")"
    codesign --force --sign "$CERT_NAME" --timestamp=none --options runtime "$dylib" 2>/dev/null || true
done

# 6. Resign main app binary with App Store entitlements
echo "[*] Resigning main app binary..."
APP_BINARY="$APP_PATH/${APP_NAME%.app}"
if [[ ! -f "$APP_BINARY" ]]; then
    # Try to find the binary
    APP_BINARY=$(find "$APP_PATH" -type f -perm +111 | head -1)
fi

# Create App Store style entitlements
APPSTORE_ENTITLEMENTS="$WORKDIR/appstore_entitlements.plist"
cat > "$APPSTORE_ENTITLEMENTS" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>application-identifier</key>
    <string>$(/usr/libexec/PlistBuddy -c "Print :Entitlements:application-identifier" "$PROVISION_PLIST")</string>
    <key>team-identifier</key>
    <string>$(\/usr/libexec/PlistBuddy -c "Print :Entitlements:com.apple.developer.team-identifier" "$PROVISION_PLIST" 2>/dev/null || echo "")</string>
    <key>get-task-allow</key>
    <false/>
    <key>aps-environment</key>
    <string>production</string>
    <key>com.apple.developer.associated-domains</key>
    <array>
        <string>applinks:*.apple.com</string>
    </array>
</dict>
</plist>
EOF

codesign --force --sign "$CERT_NAME" \
    --entitlements "$APPSTORE_ENTITLEMENTS" \
    --timestamp=none \
    --options runtime \
    "$APP_BINARY"

# 7. Resign the .app bundle itself
echo "[*] Resigning app bundle..."
codesign --force --sign "$CERT_NAME" \
    --entitlements "$APPSTORE_ENTITLEMENTS" \
    --timestamp=none \
    --options runtime \
    "$APP_PATH"

# 8. Verify signature
echo "[*] Verifying signature..."
codesign --verify --verbose=4 "$APP_PATH"
codesign -d --entitlements :- "$APP_PATH"

# 9. Repackage IPA
echo "[*] Repackaging IPA..."
cd "$WORKDIR"
zip -qr "$OUTPUT_IPA" Payload

echo "[+] Done: $OUTPUT_IPA"
echo ""
echo "Install with: ideviceinstaller -i $OUTPUT_IPA"
echo "Or drag to device in Xcode/Finder"