// BPBypassCoordinator.mm
#import "BPBypassCoordinator.h"
#import "BPEngineHardened.h"
#import "BPPACBypass.h"
#import "BPOffsets.h"
#import "BPSpoof.h"
#import <objc/runtime.h>
#import <CommonCrypto/CommonCrypto.h>
#import <sys/stat.h>
#import <sys/fcntl.h>
#import <unistd.h>
#import <stdlib.h>
#import <string.h>
#import <UIKit/UIKit.h>

// fishhook in C++
extern "C" {
#include "fishhook.h"
}

// Forward declarations for fishhook C functions
static int bp_ptrace(int request, pid_t pid, caddr_t addr, int data);
static int bp_sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen);
static int bp_sysctlbyname(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen);
static int bp_fork(void);
static int bp_task_for_pid(mach_port_name_t target, int pid, mach_port_name_t *t);
static int bp_proc_pidinfo(int pid, int flavor, uint64_t arg, void *buffer, int buffersize);
static void *bp_dlopen(const char *path, int mode);
static void *bp_dlsym(void *handle, const char *symbol);
static const char *bp_dyld_get_image_name(uint32_t index);
static const struct mach_header_64 *bp_dyld_get_image_header(uint32_t index);
static uint32_t bp_dyld_image_count(void);

@interface BPBypassCoordinator ()
@property (nonatomic) BPFeatureFlags activeFeatures;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSValue *> *patchRecords; // VA -> original bytes
@end

@implementation BPBypassCoordinator {
    BPEngineHardened *_engine;
    BOOL _initialized;
    dispatch_once_t _interposeOnce;
}

+ (instancetype)shared {
    static BPBypassCoordinator *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [BPBypassCoordinator new]; });
    return s;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _engine = [BPEngineHardened shared];
        _patchRecords = [NSMutableDictionary dictionary];
        _initialized = NO;
    }
    return self;
}

// MARK: - Initialization

- (BOOL)initializeWithFlags:(BPFeatureFlags)flags error:(NSError **)error {
    if (_initialized) return YES;

    // 0. Initialize PAC bypass (iOS 16+)
    BPPACBypass *pac = [BPPACBypass shared];
    NSError *pacErr = nil;
    if (![pac initializeWithFeatures:BPPACFeatureAll error:&pacErr]) {
        NSLog(@"[BP] PAC bypass init failed (non-fatal): %@", pacErr);
    }

    // 1. Install dyld interpose hooks FIRST (before any other code runs)
    dispatch_once(&_interposeOnce, ^{
        [BPEngineHardened installInterposeHooks];
    });

    // 2. Verify main image resolved
    if (![_engine mainImageBase]) {
        if (error) *error = [NSError errorWithDomain:@"BPBypass" code:1 userInfo:@{NSLocalizedDescriptionKey: @"main image not resolved"}];
        return NO;
    }

    // 3. Self-integrity check
    if (![_engine verifySelfIntegrity]) {
        if (error) *error = [NSError errorWithDomain:@"BPBypass" code:2 userInfo:@{NSLocalizedDescriptionKey: @"self integrity check failed"}];
        return NO;
    }

    // 4. Apply feature patches
    _activeFeatures = flags;

    if (flags & BPFeatureGodMode)        [self applyGodMode];
    if (flags & BPFeatureAliveState)     [self applyAliveState];
    if (flags & BPFeatureVehicleGod)     [self applyVehicleGod];
    if (flags & BPFeatureAntiCheatSilence) [self applyAntiCheatSilence];
    if (flags & BPFeatureAimModifiers)   [self applyAimModifiers];
    if (flags & BPFeatureHealing)        [self applyHealing];

    // 5. C-level hooks (fishhook + interpose already active)
    if (flags & BPFeatureAntiDebug)      [self applyAntiDebugHooks];
    if (flags & BPFeatureAntiJailbreak)  [self applyAntiJailbreakHooks];
    if (flags & BPFeatureFileRedirect)   apply_file_redirect_hooks();
    if (flags & BPFeatureHashSpoof)      apply_sha256_hook();
    if (flags & BPFeatureDyldHiding)     [self applyDyldHidingHooks];

    // 6. ObjC swizzles
    [self applyObjCSwizzles];

    _initialized = YES;
    NSLog(@"[BP] coordinator initialized (flags=0x%lX)", (unsigned long)flags);
    return YES;
}

// MARK: - Feature patches (pattern-based)

- (void)applyGodMode {
    [self patchAndRecord:off::kTakeDamage_Sig       bytes:off::kPatch_RET           size:4];
    [self patchAndRecord:off::kBountyTakeDamage_Sig bytes:off::kPatch_RET           size:4];
    // Add more TakeDamage variants via same sig
    NSLog(@"[BP] god mode patches applied");
}

- (void)applyAliveState {
    [self patchAndRecord:off::kIsLocalPlayerAlive_Sig bytes:off::kPatch_MOV_W0_1_RET size:8];
    [self patchAndRecord:off::kPlayerAliveStateOnEnter_Sig bytes:off::kPatch_RET size:4];
    NSLog(@"[BP] alive state patches applied");
}

- (void)applyVehicleGod {
    [self patchAndRecord:off::kRCCKillEngine_Sig    bytes:off::kPatch_RET size:4];
    [self patchAndRecord:off::kRMCKillEngine_Sig    bytes:off::kPatch_RET size:4];
    NSLog(@"[BP] vehicle god patches applied");
}

- (void)applyAntiCheatSilence {
    [self patchAndRecord:off::kReportException_Sig     bytes:off::kPatch_RET size:4];
    [self patchAndRecord:off::kReportError_Sig         bytes:off::kPatch_RET size:4];
    [self patchAndRecord:off::kEncoderIsUnused_Sig     bytes:off::kPatch_MOV_W0_0_RET size:8];
    NSLog(@"[BP] anti-cheat silence patches applied");
}

- (void)applyAimModifiers {
    [self patchAndRecord:off::kHeadShotScale_Sig bytes:off::kPatch_FMOV_S0_1_RET size:8];
    [self patchAndRecord:off::kHeadScale_Sig     bytes:off::kPatch_FMOV_S0_1_RET size:8];
    NSLog(@"[BP] aim modifier patches applied");
}

- (void)applyHealing {
    // EffectHealingDance::Update - NOP the cooldown check
    [self patchAndRecord:off::kHealingDanceUpdate_Sig bytes:off::kPatch_NOP size:4];
    NSLog(@"[BP] healing patch applied");
}

// MARK: - Patch helper with rollback support

- (BOOL)patchAndRecord:(const char *)sig bytes:(const uint8_t *)bytes size:(size_t)size {
    uint64_t va = [_engine resolveVA:sig];
    if (!va) return NO;

    // Save original bytes for verification/rollback
    uint8_t *orig = (uint8_t *)malloc(size);
    if (bpIsReadable(va)) memcpy(orig, (void *)va, size);
    NSValue *val = [NSValue valueWithBytes:orig objCType:@encode(uint8_t)];
    [_patchRecords setObject:val forKey:@(va)];
    free(orig);

    return [_engine patchSig:sig bytes:bytes size:size];
}

static inline BOOL bpIsReadable(uint64_t addr) {
    if (addr < 0x100000000) return NO;
    vm_address_t region = addr;
    vm_size_t regionSize = 0;
    vm_region_basic_info_data_64_t info;
    mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t object = MACH_PORT_NULL;
    kern_return_t kr = vm_region_64(mach_task_self(), &region, &regionSize,
                                    VM_REGION_BASIC_INFO_64, (vm_region_info_t)&info,
                                    &count, &object);
    if (kr != KERN_SUCCESS) return NO;
    if (region > addr || addr >= region + regionSize) return NO;
    return (info.protection & VM_PROT_READ) != 0;
}

// MARK: - C hooks (fishhook layer)

- (void)applyAntiDebugHooks {
    // Additional anti-debug beyond interpose
    static int (*orig_ptrace)(int, pid_t, caddr_t, int);
    static int (*orig_sysctl)(int *, u_int, void *, size_t *, void *, size_t);
    static int (*orig_sysctlbyname)(const char *, void *, size_t *, void *, size_t);
    static int (*orig_fork)(void);
    static int (*orig_task_for_pid)(mach_port_name_t, int, mach_port_name_t *);
    static int (*orig_proc_pidinfo)(int, int, uint64_t, void *, int);

    struct rebinding r[] = {
        {"ptrace",           (void *)bp_ptrace,           (void **)&orig_ptrace},
        {"sysctl",           (void *)bp_sysctl,           (void **)&orig_sysctl},
        {"sysctlbyname",     (void *)bp_sysctlbyname,     (void **)&orig_sysctlbyname},
        {"fork",             (void *)bp_fork,             (void **)&orig_fork},
        {"task_for_pid",     (void *)bp_task_for_pid,     (void **)&orig_task_for_pid},
        {"proc_pidinfo",     (void *)bp_proc_pidinfo,     (void **)&orig_proc_pidinfo},
    };
    rebind_symbols(r, sizeof(r) / sizeof(r[0]));
    NSLog(@"[BP] anti-debug fishhooks applied");
}

- (void)applyAntiJailbreakHooks {
    // Jailbreak detection paths already covered by interpose open/stat/access
    // Add dlopen/dlsym hiding
    static void *(*orig_dlopen)(const char *, int);
    static void *(*orig_dlsym)(void *, const char *);

    struct rebinding r[] = {
        {"dlopen", (void *)bp_dlopen, (void **)&orig_dlopen},
        {"dlsym",  (void *)bp_dlsym,  (void **)&orig_dlsym},
    };
    rebind_symbols(r, sizeof(r) / sizeof(r[0]));
    NSLog(@"[BP] anti-jailbreak fishhooks applied");
}

- (void)applyDyldHidingHooks {
    // Already covered by interpose dladdr/dl_iterate_phdr
    // Add _dyld_* hooks as backup
    static const char *(*orig_dyld_get_image_name)(uint32_t);
    static const struct mach_header_64 *(*orig_dyld_get_image_header)(uint32_t);
    static uint32_t (*orig_dyld_image_count)(void);

    struct rebinding r[] = {
        {"_dyld_get_image_name",  (void *)bp_dyld_get_image_name,  (void **)&orig_dyld_get_image_name},
        {"_dyld_get_image_header", (void *)bp_dyld_get_image_header, (void **)&orig_dyld_get_image_header},
        {"_dyld_image_count",     (void *)bp_dyld_image_count,     (void **)&orig_dyld_image_count},
    };
    rebind_symbols(r, sizeof(r) / sizeof(r[0]));
    NSLog(@"[BP] dyld hiding fishhooks applied");
}

// MARK: - ObjC swizzles

- (void)applyObjCSwizzles {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class fm = [NSFileManager class];
        [self swizzle:fm orig:@selector(fileExistsAtPath:) newSel:@selector(bp_fileExistsAtPath:)];
        [self swizzle:fm orig:@selector(fileExistsAtPath:isDirectory:) newSel:@selector(bp_fileExistsAtPath:isDirectory:)];
        [self swizzle:fm orig:@selector(isReadableFileAtPath:) newSel:@selector(bp_isReadableFileAtPath:)];

        Class app = [UIApplication class];
        [self swizzle:app orig:@selector(canOpenURL:) newSel:@selector(bp_canOpenURL:)];

        Class bundle = [NSBundle class];
        [self swizzle:bundle orig:@selector(pathForResource:ofType:) newSel:@selector(bp_pathForResource:ofType:)];
        [self swizzle:bundle orig:@selector(pathsForResourcesOfType:inDirectory:) newSel:@selector(bp_pathsForResourcesOfType:inDirectory:)];

        Class process = NSClassFromString(@"ProcessInfo");
        if (process) {
            [self swizzle:process orig:@selector(processName) newSel:@selector(bp_processName)];
        }
    });
    NSLog(@"[BP] ObjC swizzles applied");
}

- (void)swizzle:(Class)cls orig:(SEL)orig newSel:(SEL)newSel {
    Method o = class_getInstanceMethod(cls, orig);
    Method n = class_getInstanceMethod(cls, newSel);
    if (o && n) method_exchangeImplementations(o, n);
}

// MARK: - Runtime control

- (void)setFeature:(BPFeatureFlags)feature enabled:(BOOL)enabled {
    if (enabled) _activeFeatures |= feature;
    else _activeFeatures &= ~feature;
    // Re-initialize would be needed for full toggle; log only for now
    NSLog(@"[BP] feature 0x%lX %@", (unsigned long)feature, enabled ? @"enabled" : @"disabled");
}

- (BOOL)verifyPatches {
    BOOL allOk = YES;
    for (NSNumber *key in _patchRecords) {
        uint64_t va = [key unsignedLongLongValue];
        NSValue *val = _patchRecords[key];
        size_t len = val.length;
        uint8_t *expected = (uint8_t *)malloc(len);
        [val getValue:expected];
        if (memcmp((void *)va, expected, len) != 0) {
            NSLog(@"[BP] patch mismatch at 0x%llX", va);
            allOk = NO;
        }
        free(expected);
    }
    return allOk;
}

- (BOOL)verifyIntegrity {
    BOOL ok = [_engine verifySelfIntegrity] && [_engine verifyTextIntegrity];
    // Add PAC bypass integrity check
    BPPACBypass *pac = [BPPACBypass shared];
    ok = ok && pac.pacEnforced; // PAC should be active on iOS 16+
    return ok;
}

- (void)dumpResolvedAddresses {
    NSLog(@"[BP] mainImageBase=0x%llX slide=0x%llX", [_engine mainImageBase], [_engine mainImageSlide]);
    for (NSNumber *key in _patchRecords) {
        NSLog(@"[BP] patch 0x%llX (%zu bytes)", [key unsignedLongLongValue], [_patchRecords[key] length]);
    }
}

@end

// MARK: - C hook implementations

static int bp_ptrace(int request, pid_t pid, caddr_t addr, int data) {
    if (request == 31 || request == 0) return 0;
    extern int (*orig_ptrace)(int, pid_t, caddr_t, int);
    return orig_ptrace(request, pid, addr, data);
}

static int bp_sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    if (namelen >= 2 && name[0] == CTL_KERN && name[1] == KERN_PROC) {
        if (oldp && oldlenp) memset(oldp, 0, *oldlenp);
        return 0;
    }
    extern int (*orig_sysctl)(int *, u_int, void *, size_t *, void *, size_t);
    return orig_sysctl(name, namelen, oldp, oldlenp, newp, newlen);
}

static int bp_sysctlbyname(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    if (name && (strstr(name, "kern.proc") || strstr(name, "kern.argmax"))) {
        if (oldp && oldlenp) memset(oldp, 0, *oldlenp);
        return 0;
    }
    extern int (*orig_sysctlbyname)(const char *, void *, size_t *, void *, size_t);
    return orig_sysctlbyname(name, oldp, oldlenp, newp, newlen);
}

static int bp_fork(void) { return -1; }

static int bp_task_for_pid(mach_port_name_t target, int pid, mach_port_name_t *t) {
    if (pid == getpid()) return KERN_FAILURE;
    extern int (*orig_task_for_pid)(mach_port_name_t, int, mach_port_name_t *);
    return orig_task_for_pid(target, pid, t);
}

static int bp_proc_pidinfo(int pid, int flavor, uint64_t arg, void *buffer, int buffersize) {
    // iOS doesn't have PROC_PIDLISTFDS/PROC_PIDLISTFDINFO - use PROC_PIDTASKINFO (0x40000003) instead
    if (pid == getpid() && (flavor == 0x40000001 || flavor == 0x40000002 || flavor == 0x40000003)) {
        return 0;
    }
    extern int (*orig_proc_pidinfo)(int, int, uint64_t, void *, int);
    return orig_proc_pidinfo(pid, flavor, arg, buffer, buffersize);
}

static void *bp_dlopen(const char *path, int mode) {
    extern void *(*orig_dlopen)(const char *, int);
    if (path && (strstr(path, "Substrate") || strstr(path, "ElleKit") || strstr(path, "fishhook") || strstr(path, "frida"))) return NULL;
    return orig_dlopen(path, mode);
}

static void *bp_dlsym(void *handle, const char *symbol) {
    extern void *(*orig_dlsym)(void *, const char *);
    if (symbol && (strstr(symbol, "Substrate") || strstr(symbol, "ElleKit") || strstr(symbol, "frida"))) return NULL;
    return orig_dlsym(handle, symbol);
}

static const char *bp_dyld_get_image_name(uint32_t index) {
    extern const char *(*orig_dyld_get_image_name)(uint32_t);
    const char *name = orig_dyld_get_image_name(index);
    if (!name) return name;
    if (strstr(name, "bypass") || strstr(name, "Substrate") ||
        strstr(name, "ElleKit") || strstr(name, "fishhook") ||
        strstr(name, "frida") || strstr(name, "vesper")) {
        return "/usr/lib/libsystem_c.dylib";
    }
    return name;
}

static const struct mach_header_64 *bp_dyld_get_image_header(uint32_t index) {
    extern const struct mach_header_64 *(*orig_dyld_get_image_header)(uint32_t);
    const struct mach_header_64 *hdr = orig_dyld_get_image_header(index);
    if (hdr) {
        extern const char *(*orig_dyld_get_image_name)(uint32_t);
        const char *name = orig_dyld_get_image_name(index);
        if (name && (strstr(name, "vesper") || strstr(name, "bypass") || strstr(name, "Substrate") || strstr(name, "frida"))) return NULL;
    }
    return hdr;
}

static uint32_t bp_dyld_image_count(void) {
    extern uint32_t (*orig_dyld_image_count)(void);
    uint32_t count = orig_dyld_image_count();
    return count > 0 ? count - 1 : 0;
}

// MARK: - Swizzle implementations

@implementation NSFileManager (BPBypass)
- (BOOL)bp_fileExistsAtPath:(NSString *)path {
    if (bp_isBannedPath(path)) return NO;
    return [self bp_fileExistsAtPath:path];
}
- (BOOL)bp_fileExistsAtPath:(NSString *)path isDirectory:(BOOL *)isDir {
    if (bp_isBannedPath(path)) { if (isDir) *isDir = NO; return NO; }
    return [self bp_fileExistsAtPath:path isDirectory:isDir];
}
- (BOOL)bp_isReadableFileAtPath:(NSString *)path {
    if (bp_isBannedPath(path)) return NO;
    return [self bp_isReadableFileAtPath:path];
}
- (NSString *)bp_pathForResource:(NSString *)name ofType:(NSString *)ext {
    NSString *p = [self bp_pathForResource:name ofType:ext];
    if (bp_isBannedPath(p)) return nil;
    return p;
}
- (NSArray *)bp_pathsForResourcesOfType:(NSString *)ext inDirectory:(NSString *)dir {
    NSArray *arr = [self bp_pathsForResourcesOfType:ext inDirectory:dir];
    return [arr filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *p, NSDictionary *_) {
        return !bp_isBannedPath(p);
    }]];
}
@end

@implementation UIApplication (BPBypass)
- (BOOL)bp_canOpenURL:(NSURL *)url {
    NSString *scheme = url.scheme.lowercaseString;
    NSArray *banned = @[@"cydia", @"sileo", @"zbra", @"filza", @"frida",
                        @"unc0ver", @"taurine", @"palera1n", @"checkra1n"];
    if ([banned containsObject:scheme]) return NO;
    return [self bp_canOpenURL:url];
}
@end

@implementation NSObject (BPProcessName)
- (NSString *)bp_processName {
    // Return clean process name
    return @"UnityGame";
}
@end

// Helper for banned path check (shared)
static BOOL bp_isBannedPath(NSString *path) {
    if (!path) return NO;
    static NSArray *banned;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        banned = @[@"/Applications/Cydia.app", @"/Applications/Sileo.app",
                   @"/Applications/Zebra.app", @"/var/jb", @"/bin/bash",
                   @"/usr/sbin/sshd", @"/etc/apt", @"/private/var/lib/dpkg",
                   @"/Library/MobileSubstrate", @"/usr/lib/libsubstrate.dylib",
                   @"/usr/lib/libellekit.dylib", @"/usr/lib/libhooker.dylib",
                   @"/usr/lib/libcycript.dylib", @"/usr/bin/cycript",
                   @"/usr/lib/libfrida", @"/usr/sbin/frida-server"];
    });
    for (NSString *b in banned)
        if ([path isEqualToString:b] || [path hasPrefix:b]) return YES;
    return NO;
}