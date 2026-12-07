#!/usr/bin/env python3
# inject_and_resign.py — inject bypass dylib into IPA and resign for App Store appearance
# Usage: python3 inject_and_resign.py --ipa game.ipa --dylib build/Release-arm64e/vesper_bypass.dylib --cert "Apple Distribution: ..." --profile profile.mobileprovision --output game_patched.ipa

import argparse
import os
import sys
import subprocess
import tempfile
import shutil
import plistlib
import zipfile
from pathlib import Path

def run(cmd, check=True, capture=False):
    print(f"[CMD] {' '.join(cmd)}")
    result = subprocess.run(cmd, check=check, capture_output=capture, text=True)
    if capture:
        return result.stdout.strip()
    return ""

def find_cert(cert_name):
    result = run(["security", "find-identity", "-v", "-p", "codesigning"], capture=True)
    if cert_name not in result:
        raise ValueError(f"Certificate not found: {cert_name}\n{result}")

def inject_dylib(ipa_path, dylib_path, workdir):
    """Inject dylib into IPA using insert_dylib or manual method"""
    print("[*] Extracting IPA...")
    with zipfile.ZipFile(ipa_path, 'r') as z:
        z.extractall(workdir)

    payload_dir = Path(workdir) / "Payload"
    app_dirs = list(payload_dir.glob("*.app"))
    if not app_dirs:
        raise ValueError("No .app found")
    app_dir = app_dirs[0]
    app_name = app_dir.name
    binary_name = app_name.replace('.app', '')
    binary_path = app_dir / binary_name

    # Copy dylib into Frameworks
    frameworks_dir = app_dir / "Frameworks"
    frameworks_dir.mkdir(exist_ok=True)
    dylib_dest = frameworks_dir / Path(dylib_path).name
    shutil.copy2(dylib_path, dylib_dest)
    print(f"[*] Copied dylib to {dylib_dest}")

    # Use insert_dylib if available, otherwise manual LC_LOAD_DYLIB
    insert_dylib = shutil.which("insert_dylib")
    if insert_dylib:
        print("[*] Using insert_dylib...")
        run([insert_dylib, "--inplace", "--weak", str(dylib_dest), str(binary_path)])
    else:
        print("[*] Manual LC_LOAD_DYLIB injection...")
        # Use LIEF or manual Mach-O patching
        inject_manual(str(binary_path), f"@rpath/{dylib_dest.name}")

    # Add @rpath to binary
    run(["install_name_tool", "-add_rpath", "@executable_path/Frameworks", str(binary_path)])

    # Verify load commands
    result = run(["otool", "-l", str(binary_path)], capture=True)
    if "LC_LOAD_DYLIB" in result and dylib_dest.name in result:
        print("[+] Dylib injected successfully")
    else:
        print("[!] Warning: dylib may not be loaded")

    return app_dir

def inject_manual(binary_path, dylib_path):
    """Inject LC_LOAD_DYLIB using LIEF if available"""
    try:
        import lief
        binary = lief.parse(binary_path)
        binary.add_library(dylib_path)
        binary.write(binary_path)
        print("[+] Injected via LIEF")
    except ImportError:
        print("[!] LIEF not available, install with: pip install lief")
        # Fallback: use opcodes to patch (simplified)
        raise RuntimeError("LIEF required for manual injection")

def resign_app(app_dir, cert_name, profile_path, workdir):
    """Resign app with App Store appearance"""
    app_name = app_dir.name
    binary_name = app_name.replace('.app', '')
    binary_path = app_dir / binary_name

    # Parse provisioning profile
    prov_plist = Path(workdir) / "provision.plist"
    result = subprocess.run(["security", "cms", "-D", "-i", profile_path], capture_output=True)
    prov_plist.write_bytes(result.stdout)

    with open(prov_plist, 'rb') as f:
        prov_data = plistlib.load(f)

    entitlements = prov_data.get('Entitlements', {})
    app_id = entitlements.get('application-identifier', '')
    team_id = entitlements.get('com.apple.developer.team-identifier', '')
    if not team_id and '.' in app_id:
        team_id = app_id.split('.')[0]

    # Create App Store entitlements
    appstore_ent = {
        'application-identifier': app_id,
        'team-identifier': team_id,
        'get-task-allow': False,
        'aps-environment': 'production',
        'com.apple.developer.associated-domains': ['applinks:*.apple.com'],
    }
    # Copy relevant entitlements
    for key in ['keychain-access-groups', 'com.apple.developer.ubiquity-container-identifiers',
                'com.apple.developer.ubiquity-kvstore-identifier', 'inter-app-audio']:
        if key in entitlements:
            appstore_ent[key] = entitlements[key]

    entitlements_path = Path(workdir) / "appstore_entitlements.plist"
    with open(entitlements_path, 'wb') as f:
        plistlib.dump(appstore_ent, f, fmt=plistlib.FMT_XML)

    # Copy provisioning profile
    shutil.copy2(profile_path, app_dir / "embedded.mobileprovision")

    # Create fake receipt
    info_plist = app_dir / "Info.plist"
    with open(info_plist, 'rb') as f:
        info = plistlib.load(f)
    version = info.get('CFBundleShortVersionString', '1.0')
    bundle_id = info['CFBundleIdentifier']

    receipt_dir = app_dir / "receipt"
    receipt_dir.mkdir(exist_ok=True)
    # Minimal receipt - real one is PKCS#7 signed by Apple
    with open(receipt_dir / "receipt.json", 'w') as f:
        f.write(f'{{"bundle_id":"{bundle_id}","version":"{version}","receipt_type":"Production"}}')

    # Remove old signatures
    for p in [app_dir / "_CodeSignature", app_dir / "CodeResources"]:
        if p.exists():
            shutil.rmtree(p)

    # Resign embedded frameworks/dylibs (inside-out)
    print("[*] Resigning embedded frameworks...")
    for fw in app_dir.rglob("*.framework"):
        fw_bin = fw / fw.name.replace('.framework', '')
        if fw_bin.exists():
            run(["codesign", "--force", "--sign", cert_name, "--timestamp=none", "--options", "runtime", str(fw_bin)])
        run(["codesign", "--force", "--sign", cert_name, "--timestamp=none", "--options", "runtime", str(fw)])

    for dylib in app_dir.rglob("*.dylib"):
        run(["codesign", "--force", "--sign", cert_name, "--timestamp=none", "--options", "runtime", str(dylib)])

    # Resign main binary
    print("[*] Resigning main binary...")
    run(["codesign", "--force", "--sign", cert_name,
         "--entitlements", str(entitlements_path),
         "--timestamp=none", "--options", "runtime",
         str(binary_path)])

    # Resign app bundle
    print("[*] Resigning app bundle...")
    run(["codesign", "--force", "--sign", cert_name,
         "--entitlements", str(entitlements_path),
         "--timestamp=none", "--options", "runtime",
         str(app_dir)])

    # Verify
    run(["codesign", "--verify", "--verbose=4", str(app_dir)])
    run(["codesign", "-d", "--entitlements", "-", str(app_dir)])

def repackage_ipa(workdir, output_path):
    """Repackage IPA"""
    print("[*] Repackaging IPA...")
    output_path = Path(output_path).resolve()
    with zipfile.ZipFile(output_path, 'w', zipfile.ZIP_DEFLATED) as z:
        for file_path in (Path(workdir) / "Payload").rglob("*"):
            if file_path.is_file():
                arcname = file_path.relative_to(workdir)
                z.write(file_path, arcname)
    print(f"[+] Done: {output_path}")

def main():
    parser = argparse.ArgumentParser(description='Inject bypass dylib and resign IPA for App Store appearance')
    parser.add_argument('--ipa', required=True, help='Input IPA')
    parser.add_argument('--dylib', required=True, help='Bypass dylib path')
    parser.add_argument('--cert', required=True, help='Certificate name (Apple Distribution: ...)')
    parser.add_argument('--profile', required=True, help='Provisioning profile (.mobileprovision)')
    parser.add_argument('--output', required=True, help='Output IPA')
    args = parser.parse_args()

    for path, name in [(args.ipa, 'IPA'), (args.dylib, 'Dylib'), (args.profile, 'Profile')]:
        if not os.path.exists(path):
            print(f"[!] {name} not found: {path}")
            sys.exit(1)

    find_cert(args.cert)

    with tempfile.TemporaryDirectory() as workdir:
        workdir = Path(workdir)
        print(f"[*] Working in: {workdir}")

        app_dir = inject_dylib(args.ipa, args.dylib, workdir)
        resign_app(app_dir, args.cert, args.profile, workdir)
        repackage_ipa(workdir, args.output)

if __name__ == '__main__':
    main()