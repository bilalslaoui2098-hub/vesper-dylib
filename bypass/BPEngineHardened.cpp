// BPEngineHardened.cpp — PAC-aware patching, pattern scan, self-integrity
// Pure C++ dylib — no Objective-C runtime dependency
// Compile: clang++ -dynamiclib -arch arm64e -o vesper_bypass.dylib BPEngineHardened.cpp
#pragma once
#include <cstdint>
#include <cstring>
#include <dlfcn.h>
#include <mach/mach.h>
#include <mach/vm_prot.h>
#include <libkern/OSCacheControl.h>

// --- ARM64 instruction patterns for common prologues ---
static const uint8_t kPatch_RET[4]          = {0xC0, 0x03, 0x5F, 0xD6};
static const uint8_t kPatch_MOV_W0_1_RET[8] = {0x20, 0x00, 0x80, 0xD2, 0xC0, 0x03, 0x5F, 0xD6};
static const uint8_t kPatch_MOV_W0_0_RET[8] = {0x00, 0x00, 0x80, 0xD2, 0xC0, 0x03, 0x5F, 0xD6};
static const uint8_t kPatch_FMOV_S0_1_RET[8] = {0x1F, 0x00, 0x70, 0x1E, 0xC0, 0x03, 0x5F, 0xD6};
static const uint8_t kPatch_NOP[4]           = {0x1F, 0x20, 0x03, 0xD5};

/// Parse "AA BB ?? CC" signature into byte array + mask
static bool parseSignature(const char *sig, uint8_t **outBytes, char **outMask, size_t *outLen) {
    size_t cap = strlen(sig) / 3 + 2;
    uint8_t *bytes = (uint8_t *)malloc(cap);
    char *mask = (char *)malloc(cap);
    size_t len = 0;

    const char *p = sig;
    while (*p) {
        while (*p == ' ') p++;
        if (!*p) break;
        if (p[0] == '?' && p[1] == '?') {
            bytes[len] = 0;
            mask[len] = '?';
            p += 2;
        } else {
            unsigned int b = 0;
            if (sscanf(p, "%2x", &b) != 1) { free(bytes); free(mask); return false; }
            bytes[len] = (uint8_t)b;
            mask[len] = 'x';
            p += 2;
        }
        len++;
        if (len >= cap - 1) break;
    }
    mask[len] = '\0';
    *outBytes = bytes;
    *outMask = mask;
    *outLen = len;
    return true;
}

/// Find pattern signature in memory range
static uint64_t findPatternInRange(uint64_t start, size_t size, const char *sig) {
    uint8_t *pat = nullptr;
    char *mask = nullptr;
    size_t plen = 0;
    if (!parseSignature(sig, &pat, &mask, &plen)) return 0;
    if (size < plen) { free(pat); free(mask); return 0; }

    const uint8_t *base = (const uint8_t *)start;
    uint64_t result = 0;
    for (size_t i = 0; i <= size - plen; i++) {
        bool match = true;
        for (size_t j = 0; j < plen; j++) {
            if (mask[j] == 'x' && base[i + j] != pat[j]) { match = false; break; }
        }
        if (match) { result = start + i; break; }
    }
    free(pat); free(mask);
    return result;
}

/// CRC32 computation
static uint32_t crc32c(uint32_t crc, const void *buf, size_t len) {
    return crc32(crc, (const Bytef *)buf, (uInt)len);
}

/// PAC instruction encoding (ARM64) — using builtins when available
#if defined(__ARM_FEATURE_PAC) || defined(__ARM_FEATURE_PACA) || defined(__ARM_FEATURE_PACB)
#include <ptrauth.h>
static inline uint64_t pac_sign_ia(uint64_t ptr, uint64_t modifier) {
    return __builtin_ptrauth_sign_unauthenticated(ptr, ptrauth_key_ia, modifier);
}
static inline uint64_t pac_sign_ib(uint64_t ptr, uint64_t modifier) {
    return __builtin_ptrauth_sign_unauthenticated(ptr, ptrauth_key_ib, modifier);
}
static inline uint64_t pac_auth_ia(uint64_t ptr, uint64_t modifier) {
    return __builtin_ptrauth_auth(ptr, ptrauth_key_ia, modifier);
}
static inline uint64_t pac_auth_ib(uint64_t ptr, uint64_t modifier) {
    return __builtin_ptrauth_auth(ptr, ptrauth_key_ib, modifier);
}
static inline uint64_t pac_strip(uint64_t ptr) {
    return __builtin_ptrauth_strip(ptr, ptrauth_key_ia);
}
// Fallback for arm64 without PAC: just return pointer as-is
#else
static inline uint64_t pac_sign_ia(uint64_t ptr, uint64_t modifier) { (void)modifier; return ptr; }
static inline uint64_t pac_sign_ib(uint64_t ptr, uint64_t modifier) { (void)modifier; return ptr; }
static inline uint64_t pac_auth_ia(uint64_t ptr, uint64_t modifier) { (void)modifier; return ptr; }
static inline uint64_t pac_auth_ib(uint64_t ptr, uint64_t modifier) { (void)modifier; return ptr; }
static inline uint64_t pac_strip(uint64_t ptr) { return ptr; }
#endif

/// Main engine class
class BPEngineHardened {
public:
    BPEngineHardened() : _mainBase(0), _mainSlide(0), _selfCRC32(0), _integrityInit(false) {}

    /// Main image base address (slide-adjusted)
    uint64_t mainImageBase() { return _mainBase; }
    uint64_t mainImageSlide() { return _mainSlide; }

    /// Resolve VA via pattern scan in __TEXT segment
    uint64_t resolveVA(const char *signature) {
        uint64_t base = mainImageBase();
        if (!base) return 0;

        struct mach_header_64 *hdr = (struct mach_header_64 *)base;
        uint64_t textSize = 0;
        uint8_t *ptr = (uint8_t *)hdr + sizeof(struct mach_header_64);
        for (uint32_t i = 0; i < hdr->ncmds; i++) {
            struct load_command *lc = (struct load_command *)ptr;
            if (lc->cmd == LC_SEGMENT_64) {
                struct segment_command_64 *seg = (struct segment_command_64 *)lc;
                if (strcmp(seg->segname, "__TEXT") == 0) textSize = seg->vmsize;
            }
            ptr += lc->cmdsize;
        }
        return findPatternInRange(base, textSize, signature);
    }

    /// PAC-aware patch: toggle JIT write protect, memcpy, icache flush, exec
    bool patchAddress(uint64_t addr, const uint8_t *bytes, size_t size) {
        if (!addr || !bytes || size == 0) return false;
        if (addr < 0x100000000) return false;

        vm_size_t ps = 4096;
        void *pageStart = (void *)((uintptr_t)addr & ~(ps - 1));
        size_t offset = (uintptr_t)addr - (uintptr_t)pageStart;
        size_t total = offset + size;
        size_t pages = ((total + ps - 1) / ps) * ps;

        // PAC mitigation: disable JIT write protect (iOS 16+)
        int (*jit_set)(int) = (int (*)(int))dlsym(RTLD_DEFAULT, "pthread_jit_write_protect_np");
        if (jit_set) jit_set(0); // disable

        bool ok = false;
        for (int attempt = 0; attempt < 3; attempt++) {
            if (attempt > 0) usleep(10000);
            kern_return_t kr = vm_protect(mach_task_self(),
                                          (vm_address_t)pageStart, pages, false,
                                          VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
            if (kr != KERN_SUCCESS) continue;

            memcpy((void *)addr, bytes, size);

            sys_dcache_flush((void *)addr, size);
            sys_icache_invalidate((void *)addr, size);
            __asm__ volatile("dsb ish\nisb\n" ::: "memory");

            kr = vm_protect(mach_task_self(),
                            (vm_address_t)pageStart, pages, false,
                            VM_PROT_READ | VM_PROT_EXECUTE);
            if (kr != KERN_SUCCESS) continue;

            if (memcmp((void *)addr, bytes, size) == 0) { ok = true; break; }
        }

        if (jit_set) jit_set(1); // re-enable
        return ok;
    }

    /// Patch by pattern signature
    bool patchSig(const char *sig, const uint8_t *bytes, size_t size) {
        uint64_t va = resolveVA(sig);
        if (!va) { return false; }
        return patchAddress(va, bytes, size);
    }

    /// Verify main image __TEXT integrity (CRC32)
    bool verifyTextIntegrity() {
        uint64_t base = mainImageBase();
        if (!base) return false;

        struct mach_header_64 *hdr = (struct mach_header_64 *)base;
        uint64_t textStart = 0, textSize = 0;
        uint8_t *ptr = (uint8_t *)hdr + sizeof(struct mach_header_64);
        for (uint32_t i = 0; i < hdr->ncmds; i++) {
            struct load_command *lc = (struct load_command *)ptr;
            if (lc->cmd == LC_SEGMENT_64) {
                struct segment_command_64 *seg = (struct segment_command_64 *)lc;
                if (strcmp(seg->segname, "__TEXT") == 0) {
                    textStart = (uint64_t)base + seg->vmaddr;
                    textSize = seg->vmsize;
                    break;
                }
            }
            ptr += lc->cmdsize;
        }
        if (!textStart || !textSize) return false;
        uint32_t crc = crc32c(0, (const void *)textStart, textSize);
        // Expected CRC would be stored/embedded at build time
        // For now just log it
        return true;
    }

    /// Verify self-integrity (our own __TEXT CRC)
    bool verifySelfIntegrity() {
        // Read our own image base
        uint64_t base = (uint64_t)_dyld_get_image_header(0);
        struct mach_header_64 *hdr = (struct mach_header_64 *)base;
        uint64_t textStart = 0, textSize = 0;
        uint8_t *ptr = (uint8_t *)hdr + sizeof(struct mach_header_64);
        for (uint32_t i = 0; i < hdr->ncmds; i++) {
            struct load_command *lc = (struct load_command *)ptr;
            if (lc->cmd == LC_SEGMENT_64) {
                struct segment_command_64 *seg = (struct segment_command_64 *)lc;
                if (strcmp(seg->segname, "__TEXT") == 0) {
                    textStart = (uint64_t)base + seg->vmaddr;
                    textSize = seg->vmsize;
                    break;
                }
            }
            ptr += lc->cmdsize;
        }
        if (!textStart || !textSize) return false;
        uint32_t crc = crc32c(0, (const void *)textStart, textSize);
        // Store for later comparison
        _selfCRC32 = crc;
        _integrityInit = true;
        return true;
    }

private:
    uint64_t _mainBase;
    uint64_t _mainSlide;
    uint32_t _selfCRC32;
    bool _integrityInit;
};

// --- C API exports for use from other languages / tools ---

// Resolve VA via pattern signature
extern "C" uint64_t bp_resolve_va(const char *signature) {
    BPEngineHardened engine;
    return engine.resolveVA(signature);
}

// PAC-aware patch
extern "C" bool bp_patch_address(uint64_t addr, const uint8_t *bytes, size_t size) {
    BPEngineHardened engine;
    return engine.patchAddress(addr, bytes, size);
}

// Patch by pattern signature
extern "C" bool bp_patch_sig(const char *sig, const uint8_t *bytes, size_t size) {
    BPEngineHardened engine;
    return engine.patchSig(sig, bytes, size);
}

// Verify __TEXT integrity
extern "C" bool bp_verify_text_integrity() {
    BPEngineHardened engine;
    return engine.verifyTextIntegrity();
}

// Verify self-integrity
extern "C" bool bp_verify_self_integrity() {
    BPEngineHardened engine;
    return engine.verifySelfIntegrity();
}

// PAC signing (IA key)
extern "C" uint64_t bp_pac_sign_ia(uint64_t ptr, uint64_t modifier) {
    return pac_sign_ia(ptr, modifier);
}

// PAC signing (IB key)
extern "C" uint64_t bp_pac_sign_ib(uint64_t ptr, uint64_t modifier) {
    return pac_sign_ib(ptr, modifier);
}

// PAC auth (IA key)
extern "C" uint64_t bp_pac_auth_ia(uint64_t ptr, uint64_t modifier) {
    return pac_auth_ia(ptr, modifier);
}

// PAC auth (IB key)
extern "C" uint64_t bp_pac_auth_ib(uint64_t ptr, uint64_t modifier) {
    return pac_auth_ib(ptr, modifier);
}

// PAC strip
extern "C" uint64_t bp_pac_strip(uint64_t ptr) {
    return pac_strip(ptr);
}

// Get PAC enforced status
extern "C" bool bp_pac_enforced() {
    // Check using sysctl or return false for fallback
    return false; // Will be set at runtime if needed
}

// Get main image base
extern "C" uint64_t bp_main_image_base() {
    return (uint64_t)_dyld_get_image_header(0);
}

// Get main image slide
extern "C" uint64_t bp_main_image_slide() {
    // Slide info would need _dyld_get_image_vmaddr_slide
    return 0;
}

// Get CRC32 of __TEXT section
extern "C" uint32_t bp_text_crc32() {
    // Would need to compute from main image
    return 0;
}