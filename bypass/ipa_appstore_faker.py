#!/usr/bin/env python3
# ipa_appstore_faker.py — make IPA appear as App Store install
# Usage: python3 ipa_appstore_faker.py --ipa input.ipa --cert "Apple Distribution: ..." --profile profile.mobileprovision --output out.ipa

import argparse
import os
import sys
import subprocess
import tempfile
import shutil
import plistlib
import zipfile
import hashlib
import json
from pathlib import Path

def run(cmd, check=True, capture=False):
    """Run shell command"""
    print(f"[CMD] {' '.join(cmd)}")
    result = subprocess.run(cmd, check=check, capture_output=capture, text=True)
    if capture:
        return result.stdout.strip()
    return ""

def find_cert_in_keychain(cert_name):
    """Verify certificate exists in keychain"""
    result = run(["security", "find-identity", "-v", "-p", "codesigning"], capture=True)
    if cert_name not in result:
        raise ValueError(f"Certificate not found: {cert_name}\nAvailable:\n{result}")
    return True

def extract_provisioning_profile(profile_path, output_plist):
    """Extract provisioning profile to plist"""
    run(["security", "cms", "-D", "-i", profile_path], check=True)
    with open(output_plist, 'wb') as f:
        result = subprocess.run(["security", "cms", "-D", "-i", profile_path], capture_output=True)
        f.write(result.stdout)

def parse_provisioning_profile(profile_plist):
    """Parse provisioning profile plist"""
    with open(profile_plist, 'rb') as f:
        return plistlib.load(f)

def create_appstore_entitlements(prov_data, bundle_id, output_path):
    """Create App Store style entitlements"""
    entitlements = prov_data.get('Entitlements', {})
    app_id = entitlements.get('application-identifier', '')
    team_id = entitlements.get('com.apple.developer.team-identifier', '')

    # Extract team ID from app identifier if not present
    if not team_id and '.' in app_id:
        team_id = app_id.split('.')[0]

    appstore_ent = {
        'application-identifier': app_id,
        'team-identifier': team_id,
        'get-task-allow': False,
        'aps-environment': 'production',
        'com.apple.developer.associated-domains': ['applinks:*.apple.com'],
    }

    # Add any additional entitlements from profile
    for key in ['keychain-access-groups', 'com.apple.developer.ubiquity-container-identifiers',
                'com.apple.developer.ubiquity-kvstore-identifier', 'inter-app-audio']:
        if key in entitlements:
            appstore_ent[key] = entitlements[key]

    with open(output_path, 'wb') as f:
        plistlib.dump(appstore_ent, f, fmt=plistlib.FMT_XML)
    return appstore_ent

def create_fake_receipt(bundle_id, version, output_path):
    """Create a fake App Store receipt"""
    # This creates a minimal receipt structure
    # Real receipts are PKCS#7 signed by Apple - this is for appearance only
    receipt = {
        'bundle_id': bundle_id,
        'version': version,
        'receipt_type': 'Production',
        'in_app': [],
        'original_application_version': version,
        'receipt_creation_date': '2024-01-15 10:30:00 Etc/GMT',
        'receipt_creation_date_ms': '1705315800000',
        'receipt_creation_date_pst': '2024-01-15 02:30:00 America/Los_Angeles',
        'request_date': '2024-01-15 10:30:00 Etc/GMT',
        'request_date_ms': '1705315800000',
        'request_date_pst': '2024-01-15 02:30:00 America/Los_Angeles',
        'original_purchase_date': '2024-01-15 10:30:00 Etc/GMT',
        'original_purchase_date_ms': '1705315800000',
        'original_purchase_date_pst': '2024-01-15 02:30:00 America/Los_Angeles',
        'adam_id': 0,
        'app_item_id': 0,
        'bundle_id': bundle_id,
        'application_version': version,
        'download_id': 0,
        'version_external_identifier': 0,
    }
    with open(output_path, 'w') as f:
        json.dump(receipt, f, indent=2)

def resign_ipa(args):
    """Main resigning logic"""
    with tempfile.TemporaryDirectory() as workdir:
        workdir = Path(workdir)
        print(f"[*] Working in: {workdir}")

        # 1. Extract IPA
        print("[*] Extracting IPA...")
        with zipfile.ZipFile(args.ipa, 'r') as z:
            z.extractall(workdir)

        # Find .app
        payload_dir = workdir / "Payload"
        app_dirs = list(payload_dir.glob("*.app"))
        if not app_dirs:
            raise ValueError("No .app found in Payload")
        app_dir = app_dirs[0]
        app_name = app_dir.name
        binary_name = app_name.replace('.app', '')
        binary_path = app_dir / binary_name

        # Read Info.plist
        info_plist = app_dir / "Info.plist"
        with open(info_plist, 'rb') as f:
            info = plistlib.load(f)
        bundle_id = info['CFBundleIdentifier']
        version = info.get('CFBundleShortVersionString', '1.0')
        print(f"[*] App: {app_name}")
        print(f"[*] Bundle ID: {bundle_id}")
        print(f"[*] Version: {version}")

        # 2. Parse provisioning profile
        print("[*] Parsing provisioning profile...")
        prov_plist = workdir / "provision.plist"
        run(["security", "cms", "-D", "-i", args.profile], capture=False)
        with open(prov_plist, 'wb') as f:
            result = subprocess.run(["security", "cms", "-D", "-i", args.profile], capture_output=True)
            f.write(result.stdout)

        prov_data = parse_provisioning_profile(prov_plist)

        # Verify bundle ID
        entitlements = prov_data.get('Entitlements', {})
        prov_app_id = entitlements.get('application-identifier', '')
        if '.' in prov_app_id:
            prov_bundle_id = prov_app_id.split('.', 1)[1]
            if prov_bundle_id != bundle_id:
                print(f"[!] Bundle ID mismatch: app={bundle_id}, profile={prov_bundle_id}")
                if not args.force:
                    raise ValueError("Bundle ID mismatch. Use --force to continue.")

        # 3. Copy provisioning profile
        shutil.copy2(args.profile, app_dir / "embedded.mobileprovision")

        # 4. Remove old signature
        print("[*] Removing old signature...")
        for path in [app_dir / "_CodeSignature", app_dir / "CodeResources"]:
            if path.exists():
                shutil.rmtree(path)

        # 5. Create App Store entitlements
        print("[*] Creating App Store entitlements...")
        entitlements_path = workdir / "appstore_entitlements.plist"
        create_appstore_entitlements(prov_data, bundle_id, entitlements_path)

        # 6. Create fake receipt
        print("[*] Creating fake App Store receipt...")
        receipt_path = app_dir / "receipt"
        receipt_path.mkdir(exist_ok=True)
        create_fake_receipt(bundle_id, version, receipt_path / "receipt.json")

        # 7. Resign embedded frameworks/dylibs (inside-out)
        print("[*] Resigning embedded frameworks...")
        for fw in app_dir.rglob("*.framework"):
            fw_binary = fw / fw.name.replace('.framework', '')
            if fw_binary.exists():
                run(["codesign", "--force", "--sign", args.cert, "--timestamp=none", "--options", "runtime", str(fw_binary)])
            run(["codesign", "--force", "--sign", args.cert, "--timestamp=none", "--options", "runtime", str(fw)])

        for dylib in app_dir.rglob("*.dylib"):
            run(["codesign", "--force", "--sign", args.cert, "--timestamp=none", "--options", "runtime", str(dylib)])

        # 8. Resign main binary
        print("[*] Resigning main binary...")
        if not binary_path.exists():
            # Find executable
            for f in app_dir.rglob("*"):
                if f.is_file() and os.access(f, os.X_OK):
                    binary_path = f
                    break

        run(["codesign", "--force", "--sign", args.cert,
             "--entitlements", str(entitlements_path),
             "--timestamp=none", "--options", "runtime",
             str(binary_path)])

        # 9. Resign app bundle
        print("[*] Resigning app bundle...")
        run(["codesign", "--force", "--sign", args.cert,
             "--entitlements", str(entitlements_path),
             "--timestamp=none", "--options", "runtime",
             str(app_dir)])

        # 10. Verify
        print("[*] Verifying signature...")
        run(["codesign", "--verify", "--verbose=4", str(app_dir)])
        run(["codesign", "-d", "--entitlements", "-", str(app_dir)])

        # 11. Repackage
        print("[*] Repackaging IPA...")
        output_path = Path(args.output).resolve()
        with zipfile.ZipFile(output_path, 'w', zipfile.ZIP_DEFLATED) as z:
            for file_path in (workdir / "Payload").rglob("*"):
                if file_path.is_file():
                    arcname = file_path.relative_to(workdir)
                    z.write(file_path, arcname)

        print(f"[+] Done: {output_path}")
        return output_path

def main():
    parser = argparse.ArgumentParser(description='Resign IPA to appear as App Store install')
    parser.add_argument('--ipa', required=True, help='Input IPA path')
    parser.add_argument('--cert', required=True, help='Certificate name (e.g. "Apple Distribution: Team (ABC123)")')
    parser.add_argument('--profile', required=True, help='Provisioning profile (.mobileprovision)')
    parser.add_argument('--output', required=True, help='Output IPA path')
    parser.add_argument('--force', action='store_true', help='Force even if bundle ID mismatches')
    args = parser.parse_args()

    # Verify inputs
    for path, name in [(args.ipa, 'IPA'), (args.profile, 'Profile')]:
        if not os.path.exists(path):
            print(f"[!] {name} not found: {path}")
            sys.exit(1)

    find_cert_in_keychain(args.cert)
    resign_ipa(args)

if __name__ == '__main__':
    main()