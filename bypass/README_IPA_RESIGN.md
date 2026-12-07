# IPA Resigning for App Store Appearance

## Overview
Tools to inject the bypass dylib into an IPA and resign it so it appears as a legitimate App Store installation (valid signature, production entitlements, embedded provisioning profile, fake receipt).

## Files
- `resign_ipa.sh` — Bash script for simple resigning
- `ipa_appstore_faker.py` — Python script with more features (fake receipt, entitlements)
- `inject_and_resign.py` — All-in-one: inject dylib + resign

## Prerequisites

### 1. Apple Developer Certificate
You need a valid certificate in your login keychain:
```bash
# List available certificates
security find-identity -v -p codesigning

# Example output:
#   1) "Apple Development: Your Name (ABC123DEF)"
#   2) "Apple Distribution: Your Team (XYZ789GHI)"
```

Use the **Distribution** certificate for App Store appearance.

### 2. Provisioning Profile
- Download from Apple Developer Portal (Distribution profile)
- Must match the game's Bundle ID
- Save as `.mobileprovision`

### 3. Tools (macOS)
```bash
# Required (built-in)
codesign, security, PlistBuddy, install_name_tool, otool, zip, unzip

# Optional but recommended
pip3 install lief  # for LC_LOAD_DYLIB injection
```

## Quick Start

### Option 1: All-in-one (inject + resign)
```bash
python3 inject_and_resign.py \
  --ipa Game.ipa \
  --dylib build/Release-arm64e/vesper_bypass.dylib \
  --cert "Apple Distribution: Your Team (XYZ789GHI)" \
  --profile Game_Profile.mobileprovision \
  --output Game_Patched.ipa
```

### Option 2: Build dylib first, then inject + resign
```bash
# 1. Build bypass dylib for arm64e (PAC support)
cd bypass
./build_bypass.sh Release arm64e

# 2. Inject and resign
python3 inject_and_resign.py \
  --ipa ~/Downloads/Game.ipa \
  --dylib build/Release-arm64e/vesper_bypass.dylib \
  --cert "Apple Distribution: Your Team (XYZ789GHI)" \
  --profile ~/Downloads/Game_Profile.mobileprovision \
  --output ~/Desktop/Game_Patched.ipa
```

### Option 3: Resign only (if dylib already injected)
```bash
./resign_ipa.sh \
  Game_Patched.ipa \
  "Apple Distribution: Your Team (XYZ789GHI)" \
  Game_Profile.mobileprovision \
  Game_Final.ipa
```

## What Gets Modified

| Component | Change |
|-----------|--------|
| **Code Signature** | Re-signed with your Distribution certificate |
| **Entitlements** | `get-task-allow: false`, `aps-environment: production`, App Store app-id |
| **Provisioning Profile** | Embedded as `embedded.mobileprovision` |
| **Receipt** | Fake `receipt/receipt.json` with bundle ID + version |
| **Dylib** | Injected into `Frameworks/`, loaded via `LC_LOAD_DYLIB` + `@rpath` |
| **Frameworks** | All re-signed (inside-out) |

## Verification

After resigning, verify:
```bash
# Check signature
codesign --verify --verbose=4 Game_Patched.app

# Check entitlements
codesign -d --entitlements :- Game_Patched.app

# Check provisioning profile
security cms -D -i Game_Patched.app/embedded.mobileprovision

# Check dylib load command
otool -l Game_Patched.app/Game | grep -A2 LC_LOAD_DYLIB
```

## Installation

### On Device (no jailbreak)
```bash
# Using ideviceinstaller (libimobiledevice)
ideviceinstaller -i Game_Patched.ipa

# Or drag to device in Finder (macOS Catalina+) / Xcode Devices window
```

### With AltStore/Sideloadly
- Install the resigned IPA directly
- Will appear as "App Store" app (no "Developer" label)

## Troubleshooting

### "Bundle ID mismatch"
The provisioning profile must match the game's Bundle ID exactly.
```bash
# Check game's bundle ID
unzip -p Game.ipa 'Payload/*.app/Info.plist' | plutil -p - | grep CFBundleIdentifier

# Check profile's bundle ID
security cms -D -i profile.mobileprovision | plutil -p - | grep application-identifier
```

### "Certificate not found"
```bash
# List certificates
security find-identity -v -p codesigning

# Import certificate if needed
security import Cert.p12 -k ~/Library/Keychains/login.keychain-db
```

### "LC_LOAD_DYLIB injection failed"
Install LIEF:
```bash
pip3 install lief
```
Or use `insert_dylib` (from `dyld-shared-cache-utils` or `insert_dylib` GitHub).

### App crashes on launch
1. Check device logs: `idevicesyslog` or Xcode Console
2. Common issues:
   - Dylib not codesigned with same certificate
   - PAC bypass not compatible (needs arm64e)
   - Entitlements mismatch
   - Dylib dependencies missing

### "Provisioning profile expired"
Download a new profile from Apple Developer Portal.

## Advanced: Enterprise Distribution

For Enterprise (in-house) distribution, change entitlements:
```python
# In ipa_appstore_faker.py create_appstore_entitlements()
'aps-environment': 'production',  # or 'development' for dev profile
'get-task-allow': False,
# Add enterprise-specific entitlements from profile
```

## Security Notes

- **Do not** distribute resigned IPAs publicly — they're signed with YOUR certificate
- Each install is traceable to your Developer account
- Use for personal testing only
- Apple can revoke certificates used for unauthorized distribution

## Build Pipeline Integration

Add to your build script:
```bash
#!/bin/bash
# build_and_deploy.sh

# 1. Build bypass
cd bypass && ./build_bypass.sh Release arm64e && cd ..

# 2. Inject & resign
python3 bypass/inject_and_resign.py \
  --ipa Game.ipa \
  --dylib bypass/build/Release-arm64e/vesper_bypass.dylib \
  --cert "$DIST_CERT" \
  --profile "$PROFILE" \
  --output "Build/Game_$(date +%Y%m%d).ipa"

# 3. Deploy to device
ideviceinstaller -i "Build/Game_$(date +%Y%m%d).ipa"
```