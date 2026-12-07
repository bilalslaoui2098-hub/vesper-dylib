// BPPACBypass.h — Pointer Authentication Code bypass for iOS 16+
#pragma once
#import <Foundation/Foundation.h>
#import <mach/mach.h>
#import <sys/types.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(NSUInteger, BPPACFeature) {
    BPPACFeatureNone         = 0,
    BPPACFeatureSignGadget   = 1 << 0,  // Find and use PAC signing gadget
    BPPACFeatureAuthGadget   = 1 << 1,  // Find and use PAC auth gadget
    BPPACFeatureKeyExtract   = 1 << 2,  // Extract PAC keys via kernel read (requires kernel exploit)
    BPPACFeatureJITDisable   = 1 << 3,  // Disable JIT write protect via PAC
    BPPACFeatureAll          = 0xF,
};

/// PAC context for signing/authenticating pointers
typedef struct {
    uint64_t ia_key[2];  // Instruction Address key (IA)
    uint64_t ib_key[2];  // Instruction Address key (IB)
    uint64_t da_key[2];  // Data Address key (DA)
    uint64_t db_key[2];  // Data Address key (DB)
    uint64_t ga_key[2];  // Generic key (GA)
    BOOL keysValid;
} BPPACKeys;

@interface BPPACBypass : NSObject

+ (instancetype)shared;

/// Initialize PAC bypass with features
- (BOOL)initializeWithFeatures:(BPPACFeature)features error:(NSError **)error;

/// Sign a raw pointer with IA key (for code pointers)
- (uint64_t)signPointer:(uint64_t)ptr context:(uint64_t)context;

/// Authenticate a signed pointer
- (uint64_t)authPointer:(uint64_t)signedPtr context:(uint64_t)context;

/// Strip PAC from pointer (returns raw address)
- (uint64_t)stripPAC:(uint64_t)signedPtr;

/// Patch a PAC-protected function (handles signing automatically)
- (BOOL)patchPACProtected:(uint64_t)addr bytes:(const void *)bytes size:(size_t)size;

/// Get current PAC keys (if extracted)
- (BPPACKeys)getPACKeys;

/// Check if PAC is enforced on this device/process
@property (nonatomic, readonly) BOOL pacEnforced;

/// Check if running on iOS 16+ (PAC mandatory)
@property (nonatomic, readonly) BOOL requiresPAC;

@end

NS_ASSUME_NONNULL_END

// C API for use in fishhook/interpose contexts
#ifdef __cplusplus
extern "C" {
#endif

uint64_t bp_pac_sign_pointer(uint64_t ptr, uint64_t context);
uint64_t bp_pac_auth_pointer(uint64_t signed_ptr, uint64_t context);
uint64_t bp_pac_strip(uint64_t signed_ptr);
BOOL bp_pac_patch_protected(uint64_t addr, const void * _Nonnull bytes, size_t size);
BOOL bp_pac_init(void);
void bp_pac_get_keys(BPPACKeys * _Nonnull outKeys);

#ifdef __cplusplus
}
#endif
