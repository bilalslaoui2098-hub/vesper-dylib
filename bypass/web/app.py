#!/usr/bin/env python3
# web/app.py — Flask web interface for IPA resigning
# Run: python3 app.py (serves on http://localhost:5000)

import os
import sys
import uuid
import shutil
import tempfile
import threading
import subprocess
import plistlib
import zipfile
import json
import time
from pathlib import Path
from functools import wraps
from flask import Flask, request, jsonify, render_template, send_file, redirect, url_for, flash
from werkzeug.utils import secure_filename

app = Flask(__name__)
app.secret_key = os.environ.get('SECRET_KEY', 'dev-secret-change-in-production')
app.config['MAX_CONTENT_LENGTH'] = 2 * 1024 * 1024 * 1024  # 2GB max upload

# Job storage (in-memory, use Redis in production)
jobs = {}

UPLOAD_DIR = Path(tempfile.gettempdir()) / 'ipa_resigner_uploads'
UPLOAD_DIR.mkdir(exist_ok=True)

ALLOWED_IPA = {'ipa'}
ALLOWED_PROV = {'mobileprovision'}
ALLOWED_DYLIB = {'dylib', 'so'}
ALLOWED_CERT = {'p12', 'cer', 'pem'}

def allowed_file(filename, allowed_exts):
    return '.' in filename and filename.rsplit('.', 1)[1].lower() in allowed_exts

def run_cmd(cmd, cwd=None, timeout=300):
    """Run command, return (success, output)"""
    try:
        result = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=timeout)
        return result.returncode == 0, result.stdout + result.stderr
    except subprocess.TimeoutExpired:
        return False, "Command timed out"
    except Exception as e:
        return False, str(e)

def update_job(job_id, status, progress=0, message='', result=None, error=None):
    jobs[job_id] = {
        'status': status,  # pending, running, done, error
        'progress': progress,
        'message': message,
        'result': result,
        'error': error,
        'updated': time.time()
    }

def extract_provisioning_profile(profile_path, output_plist):
    """Extract .mobileprovision to plist"""
    success, out = run_cmd(['security', 'cms', '-D', '-i', str(profile_path)])
    if success:
        output_plist.write_bytes(out.encode())
    return success, out

def parse_provisioning_profile(plist_path):
    with open(plist_path, 'rb') as f:
        return plistlib.load(f)

def create_appstore_entitlements(prov_data, output_path):
    ent = prov_data.get('Entitlements', {})
    app_id = ent.get('application-identifier', '')
    team_id = ent.get('com.apple.developer.team-identifier', '')
    if not team_id and '.' in app_id:
        team_id = app_id.split('.')[0]

    appstore = {
        'application-identifier': app_id,
        'team-identifier': team_id,
        'get-task-allow': False,
        'aps-environment': 'production',
        'com.apple.developer.associated-domains': ['applinks:*.apple.com'],
    }
    for k in ['keychain-access-groups', 'com.apple.developer.ubiquity-container-identifiers',
              'com.apple.developer.ubiquity-kvstore-identifier', 'inter-app-audio']:
        if k in ent:
            appstore[k] = ent[k]
    with open(output_path, 'wb') as f:
        plistlib.dump(appstore, f, fmt=plistlib.FMT_XML)
    return appstore

def find_cert_in_keychain(cert_name):
    success, out = run_cmd(['security', 'find-identity', '-v', '-p', 'codesigning'])
    return cert_name in out, out

def import_cert(p12_path, password=None):
    """Import .p12 certificate to login keychain"""
    cmd = ['security', 'import', str(p12_path), '-k', '~/Library/Keychains/login.keychain-db']
    if password:
        cmd.extend(['-P', password])
    cmd.extend(['-T', '/usr/bin/codesign'])
    return run_cmd(cmd)

def process_resign(job_id, params):
    """Background task to process IPA resigning"""
    workdir = Path(tempfile.mkdtemp(prefix=f'resign_{job_id}_'))
    try:
        update_job(job_id, 'running', 5, 'Extracting IPA...')

        # 1. Extract IPA
        ipa_path = Path(params['ipa_path'])
        with zipfile.ZipFile(ipa_path, 'r') as z:
            z.extractall(workdir)

        payload_dir = workdir / 'Payload'
        app_dirs = list(payload_dir.glob('*.app'))
        if not app_dirs:
            raise ValueError('No .app found in IPA')
        app_dir = app_dirs[0]
        app_name = app_dir.name
        binary_name = app_name.replace('.app', '')
        binary_path = app_dir / binary_name

        # Read Info.plist
        with open(app_dir / 'Info.plist', 'rb') as f:
            info = plistlib.load(f)
        bundle_id = info['CFBundleIdentifier']
        version = info.get('CFBundleShortVersionString', '1.0')

        update_job(job_id, 'running', 15, 'Parsing provisioning profile...')

        # 2. Parse provisioning profile
        prov_path = Path(params['profile_path'])
        prov_plist = workdir / 'provision.plist'
        success, out = extract_provisioning_profile(prov_path, prov_plist)
        if not success:
            raise ValueError(f'Failed to parse profile: {out}')

        prov_data = parse_provisioning_profile(prov_plist)
        ent = prov_data.get('Entitlements', {})
        prov_app_id = ent.get('application-identifier', '')
        if '.' in prov_app_id:
            prov_bundle_id = prov_app_id.split('.', 1)[1]
            if prov_bundle_id != bundle_id and not params.get('force_bundle'):
                raise ValueError(f'Bundle ID mismatch: app={bundle_id}, profile={prov_bundle_id}')

        update_job(job_id, 'running', 25, 'Importing certificate...')

        # 3. Handle certificate
        cert_name = params['cert_name']
        if params.get('cert_file'):
            cert_file = Path(params['cert_file'])
            if cert_file.suffix == '.p12':
                pwd = params.get('cert_password', '')
                success, out = import_cert(cert_file, pwd if pwd else None)
                if not success:
                    raise ValueError(f'Failed to import cert: {out}')
                # Extract cert name from import output
                for line in out.split('\n'):
                    if 'Apple Distribution' in line or 'Apple Development' in line:
                        cert_name = line.strip().split('"')[1]
                        break

        # Verify cert
        success, out = find_cert_in_keychain(cert_name)
        if not success:
            raise ValueError(f'Certificate not in keychain: {cert_name}\n{out}')

        update_job(job_id, 'running', 35, 'Injecting dylib...')

        # 4. Inject dylib if provided
        if params.get('dylib_path'):
            dylib_src = Path(params['dylib_path'])
            frameworks_dir = app_dir / 'Frameworks'
            frameworks_dir.mkdir(exist_ok=True)
            dylib_dest = frameworks_dir / dylib_src.name
            shutil.copy2(dylib_src, dylib_dest)

            # Add LC_LOAD_DYLIB
            try:
                import lief
                binary = lief.parse(str(binary_path))
                binary.add_library(f'@rpath/{dylib_src.name}')
                binary.write(str(binary_path))
            except ImportError:
                # Fallback: install_name_tool only works if LC_LOAD_DYLIB already exists
                pass

            # Add rpath
            run_cmd(['install_name_tool', '-add_rpath', '@executable_path/Frameworks', str(binary_path)])

        update_job(job_id, 'running', 50, 'Creating entitlements...')

        # 5. Create App Store entitlements
        entitlements_path = workdir / 'appstore_entitlements.plist'
        create_appstore_entitlements(prov_data, entitlements_path)

        # 6. Copy provisioning profile
        shutil.copy2(prov_path, app_dir / 'embedded.mobileprovision')

        # 7. Create fake receipt
        receipt_dir = app_dir / 'receipt'
        receipt_dir.mkdir(exist_ok=True)
        with open(receipt_dir / 'receipt.json', 'w') as f:
            json.dump({'bundle_id': bundle_id, 'version': version, 'receipt_type': 'Production'}, f)

        # 8. Remove old signatures
        for p in [app_dir / '_CodeSignature', app_dir / 'CodeResources']:
            if p.exists():
                shutil.rmtree(p)

        update_job(job_id, 'running', 60, 'Resigning frameworks...')

        # 9. Resign embedded (inside-out)
        for fw in app_dir.rglob('*.framework'):
            fw_bin = fw / fw.name.replace('.framework', '')
            if fw_bin.exists():
                run_cmd(['codesign', '--force', '--sign', cert_name, '--timestamp=none', '--options', 'runtime', str(fw_bin)])
            run_cmd(['codesign', '--force', '--sign', cert_name, '--timestamp=none', '--options', 'runtime', str(fw)])

        for dylib in app_dir.rglob('*.dylib'):
            run_cmd(['codesign', '--force', '--sign', cert_name, '--timestamp=none', '--options', 'runtime', str(dylib)])

        update_job(job_id, 'running', 80, 'Resigning main binary...')

        # 10. Resign main binary
        if not binary_path.exists():
            for f in app_dir.rglob('*'):
                if f.is_file() and os.access(f, os.X_OK):
                    binary_path = f
                    break

        success, out = run_cmd(['codesign', '--force', '--sign', cert_name,
                                '--entitlements', str(entitlements_path),
                                '--timestamp=none', '--options', 'runtime',
                                str(binary_path)])
        if not success:
            raise ValueError(f'Failed to sign binary: {out}')

        update_job(job_id, 'running', 90, 'Resigning app bundle...')

        # 11. Resign app bundle
        success, out = run_cmd(['codesign', '--force', '--sign', cert_name,
                                '--entitlements', str(entitlements_path),
                                '--timestamp=none', '--options', 'runtime',
                                str(app_dir)])
        if not success:
            raise ValueError(f'Failed to sign app: {out}')

        # 12. Verify
        run_cmd(['codesign', '--verify', '--verbose=4', str(app_dir)])
        run_cmd(['codesign', '-d', '--entitlements', '-', str(app_dir)])

        update_job(job_id, 'running', 95, 'Repackaging IPA...')

        # 13. Repackage
        output_name = params.get('output_name', f'{binary_name}_resigned.ipa')
        output_path = UPLOAD_DIR / output_name
        with zipfile.ZipFile(output_path, 'w', zipfile.ZIP_DEFLATED) as z:
            for file_path in (workdir / 'Payload').rglob('*'):
                if file_path.is_file():
                    arcname = file_path.relative_to(workdir)
                    z.write(file_path, arcname)

        update_job(job_id, 'done', 100, 'Complete', result={'download': f'/download/{job_id}/{output_name}'})

    except Exception as e:
        update_job(job_id, 'error', 0, str(e), error=str(e))
    finally:
        shutil.rmtree(workdir, ignore_errors=True)

# --- Routes ---

@app.route('/')
def index():
    return render_template('index.html')

@app.route('/upload', methods=['POST'])
def upload():
    job_id = str(uuid.uuid4())[:8]
    update_job(job_id, 'pending', 0, 'Upload received')

    # Save uploaded files
    ipa_file = request.files.get('ipa')
    profile_file = request.files.get('profile')
    dylib_file = request.files.get('dylib')
    cert_file = request.files.get('cert')

    if not ipa_file or not profile_file:
        return jsonify({'error': 'IPA and provisioning profile required'}), 400

    if not allowed_file(ipa_file.filename, ALLOWED_IPA):
        return jsonify({'error': 'Invalid IPA file'}), 400
    if not allowed_file(profile_file.filename, ALLOWED_PROV):
        return jsonify({'error': 'Invalid provisioning profile'}), 400

    job_dir = UPLOAD_DIR / job_id
    job_dir.mkdir(exist_ok=True)

    ipa_path = job_dir / secure_filename(ipa_file.filename)
    ipa_file.save(ipa_path)

    profile_path = job_dir / secure_filename(profile_file.filename)
    profile_file.save(profile_path)

    params = {
        'ipa_path': str(ipa_path),
        'profile_path': str(profile_path),
        'cert_name': request.form.get('cert_name', '').strip(),
        'force_bundle': request.form.get('force_bundle') == 'true',
        'output_name': request.form.get('output_name', '').strip() or f'{Path(ipa_path).stem}_resigned.ipa',
    }

    if dylib_file and allowed_file(dylib_file.filename, ALLOWED_DYLIB):
        dylib_path = job_dir / secure_filename(dylib_file.filename)
        dylib_file.save(dylib_path)
        params['dylib_path'] = str(dylib_path)

    if cert_file and allowed_file(cert_file.filename, ALLOWED_CERT):
        cert_path = job_dir / secure_filename(cert_file.filename)
        cert_file.save(cert_path)
        params['cert_file'] = str(cert_path)
        params['cert_password'] = request.form.get('cert_password', '')

    # Validate cert name if no cert file
    if not params.get('cert_file') and not params['cert_name']:
        return jsonify({'error': 'Certificate name or .p12 file required'}), 400

    # Start background processing
    thread = threading.Thread(target=process_resign, args=(job_id, params))
    thread.daemon = True
    thread.start()

    return jsonify({'job_id': job_id, 'status_url': f'/status/{job_id}'})

@app.route('/status/<job_id>')
def status(job_id):
    job = jobs.get(job_id)
    if not job:
        return jsonify({'error': 'Job not found'}), 404
    return jsonify(job)

@app.route('/download/<job_id>/<filename>')
def download(job_id, filename):
    file_path = UPLOAD_DIR / filename
    if not file_path.exists():
        return jsonify({'error': 'File not found'}), 404
    return send_file(file_path, as_attachment=True, download_name=filename)

@app.route('/certs')
def list_certs():
    success, out = run_cmd(['security', 'find-identity', '-v', '-p', 'codesigning'])
    certs = []
    for line in out.split('\n'):
        if '"' in line and ('Apple Distribution' in line or 'Apple Development' in line):
            cert_name = line.split('"')[1]
            certs.append(cert_name)
    return jsonify({'certificates': certs})

if __name__ == '__main__':
    # Create templates directory
    templates_dir = Path(__file__).parent / 'templates'
    templates_dir.mkdir(exist_ok=True)

    print("Starting IPA Resigner Web UI on http://localhost:5000")
    app.run(host='0.0.0.0', port=5000, debug=True)