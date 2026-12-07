#!/usr/bin/env python3
# gen_sigs.py — generate BPOffsets.h signatures from IDA + Il2CppDumper
# usage: python3 gen_sigs.py --dump dump.cs --ida ida_sigs.txt --out BPOffsets.h

import argparse
import re
import os
import sys
from pathlib import Path

# --- ARM64 instruction patterns for common prologues ---
PROLOGUE_PATTERNS = [
    # Standard function prologue: stp x29, x30, [sp, #-0x10]! ; mov x29, sp
    (b'\xfd\x7b\xbf\xa9\xfd\x03\x00\x91', 'F3 0F 1E FA FD 7B BF A9 FD 03 00 91'),
    # Alternate: stp x29, x30, [sp, #-0x20]! ; mov x29, sp
    (b'\xfd\x7b\xbf\xa9\xfd\x03\x00\x91', 'F3 0F 1E FA FD 7B BF A9 FD 03 00 91'),
    # Minimal: sub sp, sp, #0x10 ; stp x29, x30, [sp]
    (b'\xff\x43\x00\xd1\xfd\x7b\x00\xa9', 'F3 0F 1E FA FF 43 00 D1 FD 7B 00 A9'),
    # No prologue (leaf): just ret or direct code
    (b'\xc0\x03\x5f\xd6', 'C0 03 5F D6'),  # ret
]

# Patch byte templates (ARM64 little-endian)
PATCH_TEMPLATES = {
    'ret':            bytes([0xC0, 0x03, 0x5F, 0xD6]),
    'mov_w0_1_ret':   bytes([0x20, 0x00, 0x80, 0xD2, 0xC0, 0x03, 0x5F, 0xD6]),
    'mov_w0_0_ret':   bytes([0x00, 0x00, 0x80, 0xD2, 0xC0, 0x03, 0x5F, 0xD6]),
    'fmov_s0_1_ret':  bytes([0x1F, 0x00, 0x70, 0x1E, 0xC0, 0x03, 0x5F, 0xD6]),
    'nop':            bytes([0x1F, 0x20, 0x03, 0xD5]),
    'branch_self':    bytes([0x00, 0x00, 0x00, 0x14]),
}

# Feature -> (Il2Cpp class::method, patch_type, description)
FEATURE_MAP = {
    'god_mode': [
        ('FragmentAttackableComponent::TakeDamage', 'ret', 'void TakeDamage()'),
        ('BountyWaitingUAV::TakeDamage', 'ret', 'void TakeDamage()'),
        ('BountyWaitingUAV::SimpleTakeDamage', 'ret', 'void SimpleTakeDamage()'),
        ('BountyWaitingUAV::RandomTakeDamageSelf', 'ret', 'void RandomTakeDamageSelf()'),
    ],
    'alive_state': [
        ('MatchGame::get_IsLocalPlayerAlive', 'mov_w0_1_ret', 'bool get_IsLocalPlayerAlive()'),
        ('PlayerAliveState::OnStateEnter', 'ret', 'void OnStateEnter()'),
    ],
    'vehicle_god': [
        ('RCC_CarControllerV3::KillEngine', 'ret', 'void KillEngine()'),
        ('RMCRealisticMotorcycleController::KillEngine', 'ret', 'void KillEngine()'),
    ],
    'anti_cheat_silence': [
        ('Debugger::ReportException', 'ret', 'void ReportException()'),
        ('Debugger::ReportError', 'ret', 'void ReportError()'),
        ('MinimalEncoderCameraHook::get_IsUnused', 'mov_w0_0_ret', 'bool get_IsUnused()'),
    ],
    'aim_modifiers': [
        ('BigHeadDataConfig::GetHeadShotDamageScale', 'fmov_s0_1_ret', 'float GetHeadShotDamageScale()'),
        ('BigHeadDataConfig::GetHeadScale', 'fmov_s0_1_ret', 'float GetHeadScale()'),
    ],
    'healing': [
        ('EffectHealingDance::Update', 'nop', 'void Update()'),
    ],
}

def parse_ida_sigs(ida_file):
    """Parse IDA signature file (one per line: NAME SIGNATURE)"""
    sigs = {}
    with open(ida_file, 'r') as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith('#'):
                continue
            parts = line.split(None, 1)
            if len(parts) == 2:
                sigs[parts[0]] = parts[1]
    return sigs

def parse_dump_cs(dump_file):
    """Parse Il2CppDumper dump.cs for method RVAs"""
    methods = {}
    pattern = re.compile(r'// RVA: 0x([0-9A-F]+).*?\b(\w+(?:<\w+>)?)\s+(\w+)\s*\(')
    with open(dump_file, 'r', encoding='utf-8', errors='ignore') as f:
        for line in f:
            m = pattern.search(line)
            if m:
                rva = int(m.group(1), 16)
                cls = m.group(2)
                method = m.group(3)
                key = f'{cls}::{method}'
                methods[key] = rva
    return methods

def bytes_to_sig(byte_seq):
    """Convert bytes to 'AA BB ?? CC' signature"""
    parts = []
    for b in byte_seq:
        if b == 0xCC:  # IDA wildcard
            parts.append('??')
        else:
            parts.append(f'{b:02X}')
    return ' '.join(parts)

def find_prologue_sig(binary_path, rva, image_base=0x100000000):
    """Extract signature from binary at RVA"""
    try:
        with open(binary_path, 'rb') as f:
            f.seek(rva)
            data = f.read(64)  # Read enough for prologue + first few insns
    except Exception as e:
        print(f'[!] Failed to read binary: {e}')
        return None

    # Try to match known prologue patterns
    for pattern_bytes, pattern_sig in PROLOGUE_PATTERNS:
        idx = data.find(pattern_bytes)
        if idx >= 0:
            # Found prologue, extract from there
            sig_bytes = data[idx:idx+32]
            return bytes_to_sig(sig_bytes)

    # Fallback: use first 32 bytes with wildcard for variable parts
    sig_bytes = data[:32]
    # Wildcard immediate values in instructions (heuristic)
    sig = []
    for i, b in enumerate(sig_bytes):
        # Rough heuristic: bytes 1-3 of 4-byte instruction often contain immediates
        if i % 4 in (1, 2, 3) and b not in (0x00, 0xFF):
            sig.append('??')
        else:
            sig.append(f'{b:02X}')
    return ' '.join(sig)

def generate_offsets_h(sigs, methods, binary_path, output_path):
    """Generate BPOffsets.h"""
    lines = [
        '// BPOffsets.h — pattern-based offset resolution (auto-generated)',
        '// clang-format off',
        '#pragma once',
        '',
        'namespace off {',
        '',
    ]

    # Feature groups
    for feature, entries in FEATURE_MAP.items():
        lines.append(f'// --- {feature.replace("_", " ").title()} ---')
        for cls_method, patch_type, desc in entries:
            const_name = cls_method.replace('::', '_').replace('<', '_').replace('>', '_')
            const_name = f'BP_{const_name}'

            # Try IDA sig first
            sig = sigs.get(const_name)
            if not sig and binary_path and cls_method in methods:
                rva = methods[cls_method]
                sig = find_prologue_sig(binary_path, rva)
                if sig:
                    print(f'[+] Generated sig for {const_name}: {sig[:80]}...')

            if not sig:
                # Fallback generic prologue
                sig = 'F3 0F 1E FA ?? ?? ?? ?? 54 00 00 94'
                print(f'[!] Using fallback sig for {const_name}')

            lines.append(f'inline constexpr const char *k{const_name}_Sig = "{sig}";')

        lines.append('')

    # Patch bytes
    lines.append('// --- Patch bytes (ARM64) ---')
    for name, bytes_val in PATCH_TEMPLATES.items():
        const_name = f'kPatch_{name.upper()}'
        hex_str = ' '.join(f'{b:02X}' for b in bytes_val)
        lines.append(f'inline constexpr uint8_t {const_name}[] = {{{hex_str}}};')

    lines.extend([
        '',
        '} // namespace off',
    ])

    with open(output_path, 'w') as f:
        f.write('\n'.join(lines))
    print(f'[+] Written to {output_path}')

def main():
    parser = argparse.ArgumentParser(description='Generate BPOffsets.h signatures')
    parser.add_argument('--dump', required=True, help='Il2CppDumper dump.cs path')
    parser.add_argument('--ida', help='IDA signatures file (name sig per line)')
    parser.add_argument('--binary', help='Game binary (GameAssembly.dll or libil2cpp.so) for sig extraction')
    parser.add_argument('--out', default='BPOffsets.h', help='Output header path')
    args = parser.parse_args()

    print('[*] Parsing Il2CppDumper dump...')
    methods = parse_dump_cs(args.dump)
    print(f'[+] Found {len(methods)} methods')

    sigs = {}
    if args.ida:
        print('[*] Parsing IDA signatures...')
        sigs = parse_ida_sigs(args.ida)
        print(f'[+] Loaded {len(sigs)} IDA signatures')

    if args.binary:
        print(f'[*] Extracting signatures from binary: {args.binary}')
        # Verify binary exists
        if not os.path.exists(args.binary):
            print(f'[!] Binary not found: {args.binary}')
            args.binary = None

    generate_offsets_h(sigs, methods, args.binary, args.out)

if __name__ == '__main__':
    main()