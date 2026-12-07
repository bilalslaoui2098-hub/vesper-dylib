# Windows Limitation: IPA Resigning Requires macOS

## The Problem

**You cannot resign iOS apps (IPA) on Windows.**

The `codesign` tool, provisioning profile handling, and Apple's code signing infrastructure **only exist on macOS**. This is a hard Apple requirement — there is no Windows port of `codesign`, `security`, `PlistBuddy`, or the cryptographic libraries they depend on.

## What Won't Work on Windows

| Tool | Windows Alternative | Works? |
|------|---------------------|--------|
| `codesign` | None | ❌ |
| `security` (keychain) | None | ❌ |
| `PlistBuddy` | `plutil` (limited) | ❌ |
| `install_name_tool` | None | ❌ |
| `lipo` | None | ❌ |
| `xcrun` | None | ❌ |
| Apple PKCS#7 verification | OpenSSL (incomplete) | ❌ |

## Windows Workarounds

### 1. Remote macOS (Recommended)
**Use a real Mac remotely:**
- **Mac mini in cloud** — MacStadium, MacinCloud, AWS EC2 Mac, GitHub Actions macOS runners
- **Your own Mac** — Enable SSH + Screen Sharing, connect via `ssh user@mac.local`
- **Team member's Mac** — Pair program via screen share

```bash
# From Windows, SSH to Mac
ssh user@mac.local

# On Mac, run the resign script
cd /path/to/vesper-dylib-main/bypass
python3 inject_and_resign.py --ipa Game.ipa --dylib build/Release-arm64e/vesper_bypass.dylib ...
```

### 2. GitHub Actions (Free macOS CI)
**`.github/workflows/resign.yml`:**
```yaml
name: Resign IPA
on:
  workflow_dispatch:
    inputs:
      ipa_url:
        description: 'IPA download URL'
        required: true
      cert_p12_b64:
        description: 'Base64 encoded .p12 certificate'
        required: true
      cert_password:
        description: 'Certificate password'
        required: true
      profile_b64:
        description: 'Base64 encoded .mobileprovision'
        required: true

jobs:
  resign:
    runs-on: macos-latest
    steps:
      - uses: actions/checkout@v4
      
      - name: Setup cert
        run: |
          echo "${{ github.event.inputs.cert_p12_b64 }}" | base64 -d > cert.p12
          security import cert.p12 -k ~/Library/Keychains/login.keychain-db -P "${{ github.event.inputs.cert_password }}" -T /usr/bin/codesign
      
      - name: Setup profile
        run: |
          echo "${{ github.event.inputs.profile_b64 }}" | base64 -d > profile.mobileprovision
      
      - name: Download IPA
        run: curl -L "${{ github.event.inputs.ipa_url }}" -o Game.ipa
      
      - name: Build bypass dylib
        run: |
          cd bypass
          ./build_bypass.sh Release arm64e
      
      - name: Resign
        run: |
          python3 bypass/inject_and_resign.py \
            --ipa Game.ipa \
            --dylib bypass/build/Release-arm64e/vesper_bypass.dylib \
            --cert "Apple Distribution: *" \
            --profile profile.mobileprovision \
            --output Game_Resigned.ipa
      
      - name: Upload artifact
        uses: actions/upload-artifact@v4
        with:
          name: resigned-ipa
          path: Game_Resigned.ipa
```

Trigger manually from GitHub web UI — downloads signed IPA as artifact.

### 3. Cloud Mac Services
| Service | Price | Notes |
|---------|-------|-------|
| **GitHub Actions** | Free (2000 min/mo) | Best for CI, manual trigger |
| **MacStadium** | $79/mo | Dedicated Mac mini |
| **MacinCloud** | $20-50/mo | Pay-as-you-go |
| **AWS EC2 Mac** | ~$1/hr | On-demand, 24hr minimum |
| **Codemagic** | Free tier | Mobile CI/CD, macOS builders |

### 4. Virtualization (Not Recommended)
| Option | Status |
|--------|--------|
| **macOS VM on Windows** | Legal gray area, slow, no GPU, `codesign` often fails |
| **Hackintosh** | Unsupported, unstable, no updates |
| **Docker macOS** | Doesn't exist (Apple license) |

### 5. Cross-Compile Only (What You CAN Do on Windows)
You **can** build the bypass dylib on Windows using cross-compilation:

```bash
# Using osxcross (Linux/WSL2)
git clone https://github.com/tpoechtrager/osxcross
# Follow build instructions — produces macOS SDK + clang for Linux

# Then cross-compile:
/path/to/osxcross/target/bin/x86_64-apple-darwin23-clang \
  -target arm64e-apple-ios15.0 \
  -dynamiclib -o vesper_bypass.dylib \
  bypass/*.m bypass/*.c \
  -framework Foundation -framework UIKit \
  -lz -Wl,-sectcreate,__DATA,__interpose,/dev/null
```

**But you still need macOS to:**
- Codesign the dylib (required for iOS 16+)
- Inject into IPA + resign

## Recommended Workflow for Windows Users

```
┌─────────────────────────────────────────────────────────────┐
│  WINDOWS                                                    │
│  1. Develop bypass code (C/ObjC/C++)                       │
│  2. Cross-compile dylib with osxcross (WSL2)               │
│  3. Push to GitHub                                          │
└─────────────────────────┬───────────────────────────────────┘
                          │ git push
                          ▼
┌─────────────────────────────────────────────────────────────┐
│  GITHUB ACTIONS (macOS runner)                             │
│  1. Build dylib natively (arm64e, PAC)                     │
│  2. Download target IPA                                     │
│  3. Inject dylib + resign with your cert/profile           │
│  4. Upload signed IPA as artifact                           │
└─────────────────────────┬───────────────────────────────────┘
                          │ download artifact
                          ▼
┌─────────────────────────────────────────────────────────────┐
│  WINDOWS                                                    │
│  5. Install via AltStore/Sideloadly/ideviceinstaller       │
└─────────────────────────────────────────────────────────────┘
```

## Quick Start: GitHub Actions (No Mac Needed)

1. **Fork this repo** or push to your own GitHub
2. **Add secrets** in GitHub repo settings:
   - `CERT_P12_B64` — `base64 -i your_cert.p12 | pbcopy`
   - `CERT_PASSWORD` — your .p12 password
   - `PROFILE_B64` — `base64 -i profile.mobileprovision | pbcopy`
3. **Run workflow** manually from Actions tab → "Resign IPA" → "Run workflow"
4. **Download** signed IPA from artifacts

## Summary

| Task | Windows | macOS | GitHub Actions |
|------|---------|-------|----------------|
| Write bypass code | ✅ | ✅ | ✅ |
| Cross-compile dylib | ✅ (osxcross) | ✅ | ✅ |
| Native build (arm64e/PAC) | ❌ | ✅ | ✅ |
| Codesign dylib | ❌ | ✅ | ✅ |
| Inject dylib into IPA | ❌ | ✅ | ✅ |
| Resign IPA (App Store) | ❌ | ✅ | ✅ |
| Install to device | ✅ (AltStore) | ✅ | ✅ |

**Bottom line:** Keep developing on Windows. Use GitHub Actions (free) for the macOS-only signing steps. No Mac hardware required.