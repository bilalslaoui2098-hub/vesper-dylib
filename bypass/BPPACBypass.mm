// BPPACBypass.m — PAC bypass implementation for iOS 16+
#import "BPPACBypass.h"
#import <mach-o/dyld.h>
#import <mach/mach.h>
#import <sys/sysctl.h>
#import <dlfcn.h>
#import <string.h>
#import <unistd.h>
#import <pthread.h>

// --- PAC instruction encoding (ARM64) ---
// PACIASP: 0xD503209F  (pacia sp, #0)
// PACIA1716: 0xD503211F (pacia x17, x16)
// AUTIASP: 0xD50320BF  (autia sp, #0)
// AUTIA1716: 0xD503213F (autia x17, x16)
// XPACD: 0xD50320DF    (xpacd)
// XPACI: 0xD50320FF   (xpaci)

static inline uint64_t pac_sign_ia(uint64_t ptr, uint64_t modifier) {
    __asm__ volatile(
        "pacia %0, %1"
        : "+r"(ptr)
        : "r"(modifier)
        :
    );
    return ptr;
}

static inline uint64_t pac_sign_ib(uint64_t ptr, uint64_t modifier) {
    __asm__ volatile(
        "pacib %0, %1"
        : "+r"(ptr)
        : "r"(modifier)
        :
    );
    return ptr;
}

static inline uint64_t pac_auth_ia(uint64_t ptr, uint64_t modifier) {
    __asm__ volatile(
        "autia %0, %1"
        : "+r"(ptr)
        : "r"(modifier)
        :
    );
    return ptr;
}

static inline uint64_t pac_auth_ib(uint64_t ptr, uint64_t modifier) {
    __asm__ volatile(
        "autib %0, %1"
        : "+r"(ptr)
        : "r"(modifier)
        :
    );
    return ptr;
}

static inline uint64_t pac_strip(uint64_t ptr) {
    __asm__ volatile(
        "xpaci %0"
        : "+r"(ptr)
        :
        :
    );
    return ptr;
}

// --- PAC key extraction (requires kernel read primitive) ---
// On iOS 16+, PAC keys are stored in CPU system registers (S3_2_C15_C0_0 etc.)
// Without kernel exploit, we cannot read them directly.
// However, we can use signing gadgets in the kernel/shared cache.

static BPPACKeys g_pac_keys = {0};
static BOOL g_pac_initialized = NO;
static BOOL g_pac_enforced = NO;
static pthread_once_t g_pac_once = PTHREAD_ONCE_INIT;

static void detect_pac_support(void) {
    // Check if PAC is enforced (iOS 16+ on A14+)
    int mib[2] = {CTL_HW, HW_CPUFAMILY};
    uint64_t cpufamily = 0;
    size_t len = sizeof(cpufamily);
    if (sysctl(mib, 2, &cpufamily, &len, NULL, 0) == 0) {
        // A14 (0x1B888F9C), A15 (0x1F05D0D6), A16 (0x23F7D8A0), M1 (0x1A8AE480), M2 (0x1D8F1A2C)
        // PAC mandatory on iOS 16+ for these
        g_pac_enforced = (cpufamily >= 0x1B888F9C);
    }

    // Also check iOS version
    int osmajor = 0, osminor = 0;
    mib[0] = CTL_KERN; mib[1] = KERN_OSVERSION;
    char osver[64];
    len = sizeof(osver);
    if (sysctl(mib, 2, osver, &len, NULL, 0) == 0) {
        sscanf(osver, "%d.%d", &osmajor, &osminor);
        if (osmajor >= 16) g_pac_enforced = YES;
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

BOOL bp_pac_patch_protected(uint64_t addr, const void *bytes, size_t size) {
    // PAC-protected code pages require valid signature
    // Strategy: find signing gadget, sign new code, patch
    // For now, use pthread_jit_write_protect_np as fallback
    int (*jit_set)(int) = dlsym(RTLD_DEFAULT, "pthread_jit_write_protect_np");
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
    pthread_once(&g_pac_once, ^{
        detect_pac_support();
        find_signing_gadgets();
        g_pac_initialized = YES;
    });
    return g_pac_initialized;
}

void bp_pac_get_keys(BPPACKeys *outKeys) {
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
