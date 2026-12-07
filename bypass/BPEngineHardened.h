// BPEngineHardened.h — PAC-aware patching, pattern scan, self-integrity
#pragma once
#import <Foundation/Foundation.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <libkern/OSCacheControl.h>
#import <sys/mman.h>
#import <dlfcn.h>
#import <string.h>
#import <stdint.h>
#import <pthread.h>

#import "BPOffsets.h"

NS_ASSUME_NONNULL_BEGIN

@interface BPEngineHardened : NSObject

+ (instancetype)shared;

/// Main image base address (slide-adjusted)
@property (nonatomic, readonly) uint64_t mainImageBase;
@property (nonatomic, readonly) uint64_t mainImageSlide;
@property (nonatomic, readonly, copy) NSString *mainImagePath;

/// Resolve VA via pattern scan in __TEXT segment
- (uint64_t)resolveVA:(const char *)signature;

/// PAC-aware patch: uses pthread_jit_write_protect_np where available
- (BOOL)patchAddress:(uint64_t)addr bytes:(const void *)bytes size:(size_t)size;

/// Convenience: patch by pattern signature
- (BOOL)patchSig:(const char *)sig bytes:(const uint8_t *)bytes size:(size_t)size;

/// Verify __TEXT integrity (CRC32)
- (BOOL)verifyTextIntegrity;

/// Install dyld interpose hooks (runs before fishhook)
+ (void)installInterposeHooks;

/// Self-integrity: CRC32 of our own __TEXT
@property (nonatomic, readonly) uint32_t selfCRC32;
- (BOOL)verifySelfIntegrity;

@end

NS_ASSUME_NONNULL_END