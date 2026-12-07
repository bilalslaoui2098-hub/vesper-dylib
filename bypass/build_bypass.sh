#!/bin/bash
# build_bypass.sh — compile bypass dylib with PAC support
# Usage: ./build_bypass.sh [Debug|Release] [arm64|arm64e]

set -euo pipefail

CONFIG="${1:-Release}"
ARCH="${2:-arm64e}"  # arm64e required for PAC
SDK="iphoneos"
DEPLOYMENT_TARGET="14.0"

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUTPUT_DIR="${PROJECT_DIR}/build/${CONFIG}-${ARCH}"
DYLIB_NAME="vesper_bypass"

mkdir -p "${OUTPUT_DIR}"

# Compiler flags
CFLAGS=(
    -arch "${ARCH}"
    -isysroot "$(xcrun --sdk ${SDK} --show-sdk-path)"
    -miphoneos-version-min="${DEPLOYMENT_TARGET}"
    -fobjc-arc
    -fvisibility=hidden
    -fvisibility-inlines-hidden
    -O3
    -flto
    -fomit-frame-pointer
    -ffunction-sections
    -fdata-sections
    -Wall
    -Wextra
    -Wno-unused-parameter
    -Wno-unused-function
    -Wno-deprecated-declarations
    -DNDEBUG
)

# PAC-specific flags for arm64e
if [[ "${ARCH}" == "arm64e" ]]; then
    CFLAGS+=(
        -mbranch-protection=standard
        -msign-return-address=all
        -mpacbti
    )
fi

# Linker flags
LDFLAGS=(
    -arch "${ARCH}"
    -isysroot "$(xcrun --sdk ${SDK} --show-sdk-path)"
    -miphoneos-version-min="${DEPLOYMENT_TARGET}"
    -dynamiclib
    -single_module
    -Wl,-dead_strip
    -Wl,-no_uuid
    -Wl,-sectcreate,__DATA,__interpose,/dev/null  # placeholder, will be filled
    -lz
    -framework Foundation
    -framework UIKit
    -framework Security
)

# Source files
SOURCES=(
    "${PROJECT_DIR}/bypass.m"
    "${PROJECT_DIR}/BPEngineHardened.m"
    "${PROJECT_DIR}/BPPACBypass.m"
    "${PROJECT_DIR}/BPBypassCoordinator.m"
    "${PROJECT_DIR}/BPSpoofHardened.m"
    "${PROJECT_DIR}/fishhook.c"
)

echo "[*] Building ${DYLIB_NAME}.dylib for ${ARCH} (${CONFIG})..."
echo "[*] Output: ${OUTPUT_DIR}"

# Compile each source to object
OBJS=()
for src in "${SOURCES[@]}"; do
    obj="${OUTPUT_DIR}/$(basename "${src%.*}").o"
    OBJS+=("${obj}")
    echo "[CC] ${src}"
    xcrun clang "${CFLAGS[@]}" -c "${src}" -o "${obj}" \
        -I"${PROJECT_DIR}" \
        -I"${PROJECT_DIR}/../Helper" \
        -I"${PROJECT_DIR}/../KittyMemory" \
        -I"${PROJECT_DIR}/../IMGUI" \
        -I"${PROJECT_DIR}/../fmt"
done

# Create interpose section
INTERPOSE_OBJ="${OUTPUT_DIR}/interpose.o"
cat > "${OUTPUT_DIR}/interpose.c" <<'EOF'
// Interpose section linker helper
// This ensures __DATA,__interpose section is created
__attribute__((used, section("__DATA,__interpose")))
static const struct { void *replacement; void *original; } dummy_interpose = {0, 0};
EOF
xcrun clang "${CFLAGS[@]}" -c "${OUTPUT_DIR}/interpose.c" -o "${INTERPOSE_OBJ}"
OBJS+=("${INTERPOSE_OBJ}")

# Link dylib
echo "[LD] ${DYLIB_NAME}.dylib"
xcrun clang "${LDFLAGS[@]}" "${OBJS[@]}" -o "${OUTPUT_DIR}/${DYLIB_NAME}.dylib"

# Strip symbols (keep only necessary)
echo "[STRIP] stripping symbols..."
xcrun strip -x "${OUTPUT_DIR}/${DYLIB_NAME}.dylib"

# Code sign (ad-hoc for development)
echo "[CODESIGN] ad-hoc signing..."
codesign --force --sign - --entitlements=- "${OUTPUT_DIR}/${DYLIB_NAME}.dylib" 2>/dev/null || true

# Verify
echo "[VERIFY] checking binary..."
file "${OUTPUT_DIR}/${DYLIB_NAME}.dylib"
otool -hv "${OUTPUT_DIR}/${DYLIB_NAME}.dylib" | head -20
otool -l "${OUTPUT_DIR}/${DYLIB_NAME}.dylib" | grep -A2 "__interpose" || echo "  (no __interpose section found)"

echo "[+] Done: ${OUTPUT_DIR}/${DYLIB_NAME}.dylib"

# Generate signature file template for gen_sigs.py
cat > "${OUTPUT_DIR}/ida_sigs_template.txt" <<'EOF'
# IDA signatures for gen_sigs.py
# Format: NAME SIGNATURE
# Example:
# BP_FragmentAttackableComponent_TakeDamage F3 0F 1E FA FD 7B BF A9 FD 03 00 94
EOF

echo "[+] Template sig file: ${OUTPUT_DIR}/ida_sigs_template.txt"