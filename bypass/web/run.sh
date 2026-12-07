#!/bin/bash
# run.sh — start the web UI for IPA resigning

set -euo pipefail

cd "$(dirname "$0")"

# Check Python
if ! command -v python3 &> /dev/null; then
    echo "[!] python3 not found"
    exit 1
fi

# Check/Install dependencies
if [[ ! -d "venv" ]]; then
    echo "[*] Creating virtual environment..."
    python3 -m venv venv
fi

source venv/bin/activate

echo "[*] Installing dependencies..."
pip install -q --upgrade pip
pip install -q -r requirements.txt

# Check for codesign tools
for tool in codesign security PlistBuddy install_name_tool otool; do
    if ! command -v $tool &> /dev/null; then
        echo "[!] $tool not found — install Xcode Command Line Tools: xcode-select --install"
        exit 1
    fi
done

# Check for lief
python3 -c "import lief" 2>/dev/null || echo "[!] lief not fully installed — dylib injection may not work"

echo "[+] Starting web server on http://localhost:5000"
echo "[+] Open in browser and upload IPA + provisioning profile + certificate"
python3 app.py