// BPBypassCoordinator.h — unified high-level bypass entry point
#pragma once
#import <Foundation/Foundation.h>
#import "BPEngineHardened.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(NSUInteger, BPFeatureFlags) {
    BPFeatureGodMode          = 1 << 0,
    BPFeatureAliveState       = 1 << 1,
    BPFeatureVehicleGod       = 1 << 2,
    BPFeatureAntiCheatSilence = 1 << 3,
    BPFeatureAimModifiers     = 1 << 4,
    BPFeatureHealing          = 1 << 5,
    BPFeatureAntiDebug        = 1 << 6,
    BPFeatureAntiJailbreak    = 1 << 7,
    BPFeatureFileRedirect     = 1 << 8,
    BPFeatureHashSpoof        = 1 << 9,
    BPFeatureDyldHiding       = 1 << 10,
    BPFeatureAll              = 0x7FF,
};

@interface BPBypassCoordinator : NSObject

+ (instancetype)shared;

/// Initialize all layers in correct order
- (BOOL)initializeWithFlags:(BPFeatureFlags)flags error:(NSError **)error;

/// Enable/disable features at runtime
- (void)setFeature:(BPFeatureFlags)feature enabled:(BOOL)enabled;

/// Verify all active patches still applied
- (BOOL)verifyPatches;

/// Self-integrity check
- (BOOL)verifyIntegrity;

/// Dump resolved addresses for debugging
- (void)dumpResolvedAddresses;

/// Current feature flags
@property (nonatomic, readonly) BPFeatureFlags activeFeatures;

@end

NS_ASSUME_NONNULL_END