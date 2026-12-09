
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


// PAC-aware patch


// Patch by pattern signature


// Verify __TEXT integrity


// Verify self-integrity


// PAC signing







// Main image info



// C-level hooks (Mach only, no fishhook)






// File redirect (no ObjC)






