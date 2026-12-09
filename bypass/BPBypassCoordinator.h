
#import <Foundation/Foundation.h>
#import "BPEngineHardened.h"
#import "BPPACBypass.h"
#import "BPOffsets.h"
#import "BPSpoof.h"

typedef NS_OPTIONS(NSUInteger, BPFeatureFlags) {
    BPFeatureGodMode = 1 << 0,
    BPFeatureAliveState = 1 << 1,
    BPFeatureVehicleGod = 1 << 2,
    BPFeatureAntiCheatSilence = 1 << 3,
    BPFeatureAimModifiers = 1 << 4,
    BPFeatureHealing = 1 << 5,
    BPFeatureAntiDebug = 1 << 6,
    BPFeatureAntiJailbreak = 1 << 7,
    BPFeatureFileRedirect = 1 << 8,
    BPFeatureHashSpoof = 1 << 9,
    BPFeatureDyldHiding = 1 << 10,
};

@interface BPBypassCoordinator : NSObject {
    BPEngineHardened *_engine;
    NSMutableDictionary *_patchRecords;
    BOOL _initialized;
    BPFeatureFlags _activeFeatures;
    dispatch_once_t _interposeOnce;
}
+ (instancetype)shared;
- (BOOL)initializeWithFlags:(BPFeatureFlags)flags error:(NSError **)error;
- (void)applyGodMode;
- (void)applyAliveState;
- (void)applyVehicleGod;
- (void)applyAntiCheatSilence;
- (void)applyAimModifiers;
- (void)applyHealing;
- (void)applyAntiDebugHooks;
- (void)applyAntiJailbreakHooks;
- (void)applyDyldHidingHooks;
- (void)applyObjCSwizzles;
@end

#import <Foundation/Foundation.h>
#import "BPEngineHardened.h"
#import "BPPACBypass.h"
#import "BPOffsets.h"
#import "BPSpoof.h"

typedef NS_OPTIONS(NSUInteger, BPFeatureFlags) {
    BPFeatureGodMode = 1 << 0,
    BPFeatureAliveState = 1 << 1,
    BPFeatureVehicleGod = 1 << 2,
    BPFeatureAntiCheatSilence = 1 << 3,
    BPFeatureAimModifiers = 1 << 4,
    BPFeatureHealing = 1 << 5,
    BPFeatureAntiDebug = 1 << 6,
};


// BPBypassCoordinator.h â€” C++ coordinator interface (compatible with C++, ObjC++)
#pragma once

#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <sys/stat.h>

// Resolve VA via pattern signature
extern "C" uint64_t bp_resolve_va(const char *signature);

// PAC-aware patch
extern "C" bool bp_patch_address(uint64_t addr, const uint8_t *bytes, size_t size);

// Patch by pattern signature
extern "C" bool bp_patch_sig(const char *sig, const uint8_t *bytes, size_t size);

// Verify __TEXT integrity
extern "C" bool bp_verify_text_integrity();

// Verify self-integrity
extern "C" bool bp_verify_self_integrity();

// PAC signing
extern "C" uint64_t bp_pac_sign_ia(uint64_t ptr, uint64_t modifier);
extern "C" uint64_t bp_pac_sign_ib(uint64_t ptr, uint64_t modifier);
extern "C" uint64_t bp_pac_auth_ia(uint64_t ptr, uint64_t modifier);
extern "C" uint64_t bp_pac_auth_ib(uint64_t ptr, uint64_t modifier);
extern "C" uint64_t bp_pac_strip(uint64_t ptr);
extern "C" bool bp_pac_enforced_status();

// Main image info
extern "C" uint64_t bp_main_image_base();
extern "C" uint32_t bp_text_crc32();

// C-level hooks (Mach only, no fishhook)
extern "C" int bp_ptrace(int request, int pid, int addr, int data);
extern "C" int bp_sysctl(int *name, int namelen, void *oldp, int *oldlenp, void *newp, int newlen);
extern "C" int bp_fork();
extern "C" int bp_task_for_pid(int target, int pid);
extern "C" int bp_proc_pidinfo(int pid, int flavor, uint64_t arg, void *buffer, int buffersize);

// File redirect (no ObjC)
extern "C" int bp_redirect_open(const char *path, int oflag, ...);
extern "C" FILE *bp_redirect_fopen(const char *path, const char *mode);
extern "C" int bp_redirect_stat(const char *path, struct stat *buf);
extern "C" int bp_redirect_access(const char *path, int amode);

