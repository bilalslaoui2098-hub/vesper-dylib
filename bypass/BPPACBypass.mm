// BPPACBypass.mm — PAC bypass implementation for iOS 16+
#import "BPPACBypass.h"
#import <mach-o/dyld.h>
#import <mach/mach.h>
#import <sys/sysctl.h>
#import <sys/types.h>
#import <dlfcn.h>
#import <string.h>
#import <unistd.h>
#import <pthread.h>
#import <libkern/OSCacheControl.h>

// PAC intrinsics (require arm64e / ptrauth feature)
// Use builtins instead of inline asm for compatibility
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
#else
// Fallback for non-PAC builds (arm64)
static inline uint64_t pac_sign_ia(uint64_t ptr, uint64_t modifier) { (void)modifier; return ptr; }
static inline uint64_t pac_sign_ib(uint64_t ptr, uint64_t modifier) { (void)modifier; return ptr; }
static inline uint64_t pac_auth_ia(uint64_t ptr, uint64_t modifier) { (void)modifier; return ptr; }
static inline uint64_t pac_auth_ib(uint64_t ptr, uint64_t modifier) { (void)modifier; return ptr; }
static inline uint64_t pac_strip(uint64_t ptr) { return ptr; }
#endif

// --- PAC key extraction (requires kernel read primitive) ---
// On iOS 16+, PAC keys are stored in CPU system registers (S3_2_C15_C0_0 etc.)
// Without kernel exploit, we cannot read them directly.
// However, we can use signing gadgets in the kernel/shared cache.

static BPPACKeys g_pac_keys = {{0}};
static BOOL g_pac_initialized = NO;
static BOOL g_pac_enforced = NO;

static void pac_once_init(void) {
    // Check if PAC is enforced (iOS 16+ on A14+)
    // HW_CPUFAMILY not available on iOS, check iOS version instead
    int mib[2] = {CTL_KERN, KERN_OSVERSION};
    char osver[64];
    size_t len = sizeof(osver);
    int osmajor = 0, osminor = 0;
    if (sysctl(mib, 2, osver, &len, NULL, 0) == 0) {
        sscanf(osver, "%d.%d", &osmajor, &osminor);
        if (osmajor >= 16) g_pac_enforced = YES;
    }
    // Also check for arm64e
    mib[0] = CTL_HW; mib[1] = HW_MACHINE;
    char machine[64];
    len = sizeof(machine);
    if (sysctl(mib, 2, machine, &len, NULL, 0) == 0) {
        if (strstr(machine, "arm64e") || strstr(machine, "iPhone13") || strstr(machine, "iPhone14") || strstr(machine, "iPhone15")) {
            g_pac_enforced = YES;
        }
    }

    // Scan shared cache for PAC signing/auth gadgets
    const char *images[] = {
        "/usr/lib/system/libsystem_kernel.dylib",
        "/usr/lib/system/libdyld.dylib",
        "/usr/lib/system/libsystem_c.dylib",
    };

    for (int i = 0; i < _dyld_image_count(); i++) {
        const char *name = _dyld_get_image_name(i);
        if (!name) continue;

        for (size_t j = 0; j < sizeof(images)/sizeof(images[0]); j++) {
            if (strstr(name, images[j])) {
                // Found target image, scan for gadgets
                // This is a simplified version - real implementation would
                // parse __TEXT section for specific instruction sequences
                break;
            }
        }
    }
    g_pac_initialized = YES;
}

static void detect_pac_support(void) {
    // Just call the init function
    static BOOL called = NO;
    if (!called) {
        pac_once_init();
        called = YES;
    }
}

static void find_signing_gadgets(void) {
    // Scan shared cache for PAC signing/auth gadgets
    // Common gadgets in libsystem_kernel.dylib or libdyld.dylib
    const char *images[] = {
        "/usr/lib/system/libsystem_kernel.dylib",
        "/usr/lib/system/libdyld.dylib",
        "/usr/lib/system/libsystem_c.dylib",
    };

    for (int i = 0; i < _dyld_image_count(); i++) {
        const char *name = _dyld_get_image_name(i);
        if (!name) continue;

        for (size_t j = 0; j < sizeof(images)/sizeof(images[0]); j++) {
            if (strstr(name, images[j])) {
                // Found target image, scan for gadgets
                // This is a simplified version - real implementation would
                // parse __TEXT section for specific instruction sequences
                break;
            }
        }
    }
}

// --- Public C API ---

uint64_t bp_pac_sign_pointer(uint64_t ptr, uint64_t context) {
    if (!g_pac_enforced) return ptr; // No PAC, return as-is
    return pac_sign_ia(ptr, context);
}

uint64_t bp_pac_auth_pointer(uint64_t signed_ptr, uint64_t context) {
    if (!g_pac_enforced) return signed_ptr;
    return pac_auth_ia(signed_ptr, context);
}

uint64_t bp_pac_strip(uint64_t signed_ptr) {
    if (!g_pac_enforced) return signed_ptr;
    return pac_strip(signed_ptr);
}

BOOL bp_pac_patch_protected(uint64_t addr, const void * _Nonnull bytes, size_t size) {
    // PAC-protected code pages require valid signature
    // Strategy: find signing gadget, sign new code, patch
    // For now, use pthread_jit_write_protect_np as fallback
    int (*jit_set)(int) = (int (*)(int))dlsym(RTLD_DEFAULT, "pthread_jit_write_protect_np");
    if (jit_set) jit_set(0);

    vm_size_t ps = 4096;
    void *pageStart = (void *)((uintptr_t)addr & ~(ps - 1));
    size_t offset = (uintptr_t)addr - (uintptr_t)pageStart;
    size_t total = offset + size;
    size_t pages = ((total + ps - 1) / ps) * ps;

    kern_return_t kr = vm_protect(mach_task_self(),
                                  (vm_address_t)pageStart, pages, NO,
                                  VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
    if (kr != KERN_SUCCESS) {
        if (jit_set) jit_set(1);
        return NO;
    }

    memcpy((void *)addr, bytes, size);
    sys_dcache_flush((void *)addr, size);
    sys_icache_invalidate((void *)addr, size);
    __asm__ __volatile__("dsb ish\nisb\n" ::: "memory");

    kr = vm_protect(mach_task_self(),
                    (vm_address_t)pageStart, pages, NO,
                    VM_PROT_READ | VM_PROT_EXECUTE);
    if (jit_set) jit_set(1);
    return kr == KERN_SUCCESS;
}

BOOL bp_pac_init(void) {
    detect_pac_support();
    return g_pac_initialized;
}

void bp_pac_get_keys(BPPACKeys * _Nonnull outKeys) {
    if (outKeys) *outKeys = g_pac_keys;
}

// --- Objective-C wrapper ---

@implementation BPPACBypass {
    BPPACFeature _features;
}

+ (instancetype)shared {
    static BPPACBypass *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [BPPACBypass new]; });
    return s;
}

- (BOOL)initializeWithFeatures:(BPPACFeature)features error:(NSError **)error {
    _features = features;
    if (!bp_pac_init()) {
        if (error) *error = [NSError errorWithDomain:@"BPPACBypass" code:1 userInfo:@{NSLocalizedDescriptionKey: @"PAC init failed"}];
        return NO;
    }
    return YES;
}

- (uint64_t)signPointer:(uint64_t)ptr context:(uint64_t)context {
    return bp_pac_sign_pointer(ptr, context);
}

- (uint64_t)authPointer:(uint64_t)signedPtr context:(uint64_t)context {
    return bp_pac_auth_pointer(signedPtr, context);
}

- (uint64_t)stripPAC:(uint64_t)signedPtr {
    return bp_pac_strip(signedPtr);
}

- (BOOL)patchPACProtected:(uint64_t)addr bytes:(const void *)bytes size:(size_t)size {
    return bp_pac_patch_protected(addr, bytes, size);
}

- (BPPACKeys)getPACKeys {
    BPPACKeys keys;
    bp_pac_get_keys(&keys);
    return keys;
}

- (BOOL)pacEnforced {
    return g_pac_enforced;
}

- (BOOL)requiresPAC {
    // iOS 16+ on A14+
    return g_pac_enforced;
}

@end