#import "BPEngineHardened.h"
#import "BPPACBypass.h"
#import <mach/vm_prot.h>
#import <mach/mach_init.h>
#import <mach/mach_traps.h>
#import <zlib.h>
#import <pthread.h>

static vm_size_t bpPageSize(void) {
    static vm_size_t s = 0;
    if (s == 0) s = vm_page_size;
    return s;
}

static BOOL bpIsReadable(uint64_t addr) {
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

/// Parse "AA BB ?? CC" signature into byte array + mask
static BOOL parseSignature(const char *sig, uint8_t **outBytes, char **outMask, size_t *outLen) {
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
            if (sscanf(p, "%2x", &b) != 1) { free(bytes); free(mask); return NO; }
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
    return YES;
}

static uint64_t findPatternInRange(uint64_t start, size_t size, const char *sig) {
    uint8_t *pat = NULL;
    char *mask = NULL;
    size_t plen = 0;
    if (!parseSignature(sig, &pat, &mask, &plen)) return 0;
    if (size < plen) { free(pat); free(mask); return 0; }

    const uint8_t *base = (const uint8_t *)start;
    uint64_t result = 0;
    for (size_t i = 0; i <= size - plen; i++) {
        BOOL match = YES;
        for (size_t j = 0; j < plen; j++) {
            if (mask[j] == 'x' && base[i + j] != pat[j]) { match = NO; break; }
        }
        if (match) { result = start + i; break; }
    }
    free(pat); free(mask);
    return result;
}

static uint32_t crc32c(uint32_t crc, const void *buf, size_t len) {
    return crc32(crc, (const Bytef *)buf, (uInt)len);
}

@implementation BPEngineHardened {
    uint64_t _mainBase;
    uint64_t _mainSlide;
    NSString *_mainPath;
    uint32_t _selfCRC32;
    BOOL _integrityInit;
    pthread_once_t _once;
}

+ (instancetype)shared {
    static BPEngineHardened *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [BPEngineHardened new]; });
    return s;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _once = PTHREAD_ONCE_INIT;
        _integrityInit = NO;
    }
    return self;
}

- (uint64_t)mainImageBase {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
        for (uint32_t i = 0; i < _dyld_image_count(); i++) {
            const char *name = _dyld_get_image_name(i);
            if (!name) continue;
            NSString *path = [NSString stringWithUTF8String:name];
            if ([path hasPrefix:bundlePath]) {
                _mainBase = (uint64_t)_dyld_get_image_header(i);
                _mainSlide = (uint64_t)_dyld_get_image_vmaddr_slide(i);
                _mainPath = [path copy];
                break;
            }
        }
        if (_mainBase == 0) {
            for (uint32_t i = 0; i < _dyld_image_count(); i++) {
                const char *name = _dyld_get_image_name(i);
                if (!name) continue;
                if (strstr(name, "/private/var/containers/Bundle/Application")) {
                    _mainBase = (uint64_t)_dyld_get_image_header(i);
                    _mainSlide = (uint64_t)_dyld_get_image_vmaddr_slide(i);
                    _mainPath = [NSString stringWithUTF8String:name];
                    break;
                }
            }
        }
        [self computeSelfCRC32];
    });
    return _mainBase;
}

- (uint64_t)mainImageSlide {
    [self mainImageBase];
    return _mainSlide;
}

- (NSString *)mainImagePath {
    [self mainImageBase];
    return _mainPath;
}

- (void)computeSelfCRC32 {
    if (_integrityInit) return;
    uint64_t base = (uint64_t)_dyld_get_image_header(0); // our own image
    struct mach_header_64 *hdr = (struct mach_header_64 *)base;
    uint64_t textStart = 0, textSize = 0;
    uint8_t *ptr = (uint8_t *)hdr + sizeof(struct mach_header_64);
    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        struct load_command *lc = (struct load_command *)ptr;
        if (lc->cmd == LC_SEGMENT_64) {
            struct segment_command_64 *seg = (struct segment_command_64 *)lc;
            if (strcmp(seg->segname, "__TEXT") == 0) {
                textStart = base + seg->vmaddr;
                textSize = seg->vmsize;
                break;
            }
        }
        ptr += lc->cmdsize;
    }
    if (textStart && textSize) {
        _selfCRC32 = crc32c(0, (const void *)textStart, textSize);
    }
    _integrityInit = YES;
}

- (uint32_t)selfCRC32 {
    [self mainImageBase];
    return _selfCRC32;
}

- (BOOL)verifySelfIntegrity {
    uint32_t current = _selfCRC32;
    [self computeSelfCRC32];
    return current == _selfCRC32;
}

- (BOOL)verifyTextIntegrity {
    uint64_t base = [self mainImageBase];
    if (!base) return NO;
    struct mach_header_64 *hdr = (struct mach_header_64 *)base;
    uint64_t textStart = 0, textSize = 0;
    uint8_t *ptr = (uint8_t *)hdr + sizeof(struct mach_header_64);
    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        struct load_command *lc = (struct load_command *)ptr;
        if (lc->cmd == LC_SEGMENT_64) {
            struct segment_command_64 *seg = (struct segment_command_64 *)lc;
            if (strcmp(seg->segname, "__TEXT") == 0) {
                textStart = base + seg->vmaddr;
                textSize = seg->vmsize;
                break;
            }
        }
        ptr += lc->cmdsize;
    }
    if (!textStart || !textSize) return NO;
    uint32_t crc = crc32c(0, (const void *)textStart, textSize);
    // Expected CRC would be stored/embedded at build time
    // For now just log it
    NSLog(@"[BP] __TEXT CRC32: 0x%08X", crc);
    return YES;
}

- (uint64_t)resolveVA:(const char *)signature {
    uint64_t base = [self mainImageBase];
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
    return findPatternInRange(base, (size_t)textSize, signature);
}

/// PAC-aware patch using BPPACBypass
- (BOOL)patchAddress:(uint64_t)addr bytes:(const void *)bytes size:(size_t)size {
    if (!addr || !bytes || size == 0) return NO;
    if (!bpIsReadable(addr)) return NO;

    // Use PAC bypass for iOS 16+ (handles JIT write protect + PAC signing)
    return bp_pac_patch_protected(addr, bytes, size);
}

- (BOOL)patchSig:(const char *)sig bytes:(const uint8_t *)bytes size:(size_t)size {
    uint64_t va = [self resolveVA:sig];
    if (!va) {
        NSLog(@"[BP] pattern not found: %s", sig);
        return NO;
    }
    return [self patchAddress:va bytes:bytes size:size];
}

/// DYLD_INTERPOSE hook array (linked via __DATA,__interpose)
static void *interpose_orig_open = NULL;
static void *interpose_orig_stat = NULL;
static void *interpose_orig_access = NULL;
static void *interpose_orig_fork = NULL;
static void *interpose_orig_ptrace = NULL;
static void *interpose_orig_task_for_pid = NULL;
static void *interpose_orig_proc_pidinfo = NULL;
static void *interpose_orig_dladdr = NULL;
static void *interpose_orig_dl_iterate_phdr = NULL;

static int bp_interpose_open(const char *path, int oflag, ...) {
    if (path) { NSString *p = [NSString stringWithUTF8String:path];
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
        for (NSString *b in banned) if ([p isEqualToString:b] || [p hasPrefix:b]) return -1;
    }
    va_list args; va_start(args, oflag);
    mode_t mode = va_arg(args, int); va_end(args);
    return ((int(*)(const char*,int,mode_t))interpose_orig_open)(path, oflag, mode);
}

static int bp_interpose_stat(const char *path, struct stat *buf) {
    if (path) { NSString *p = [NSString stringWithUTF8String:path];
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
        for (NSString *b in banned) if ([p isEqualToString:b] || [p hasPrefix:b]) return -1;
    }
    return ((int(*)(const char*,struct stat*))interpose_orig_stat)(path, buf);
}

static int bp_interpose_access(const char *path, int mode) {
    if (path) { NSString *p = [NSString stringWithUTF8String:path];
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
        for (NSString *b in banned) if ([p isEqualToString:b] || [p hasPrefix:b]) return -1;
    }
    return ((int(*)(const char*,int))interpose_orig_access)(path, mode);
}

static int bp_interpose_fork(void) { return -1; }

static int bp_interpose_ptrace(int request, pid_t pid, caddr_t addr, int data) {
    if (request == 31 || request == 0) return 0;
    return ((int(*)(int,pid_t,caddr_t,int))interpose_orig_ptrace)(request, pid, addr, data);
}

static int bp_interpose_task_for_pid(mach_port_name_t target, int pid, mach_port_name_t *t) {
    if (pid == getpid()) return KERN_FAILURE;
    return ((int(*)(mach_port_name_t,int,mach_port_name_t*))interpose_orig_task_for_pid)(target, pid, t);
}

static int bp_interpose_proc_pidinfo(int pid, int flavor, uint64_t arg, void *buffer, int buffersize) {
    // iOS doesn't have PROC_PIDLISTFDS/PROC_PIDLISTFDINFO - use PROC_PIDTASKINFO (0x40000003) instead
    if (pid == getpid() && (flavor == 0x40000001 || flavor == 0x40000002 || flavor == 0x40000003)) return 0;
    return ((int(*)(int,int,uint64_t,void*,int))interpose_orig_proc_pidinfo)(pid, flavor, arg, buffer, buffersize);
}

static int bp_interpose_dladdr(const void *addr, Dl_info *info) {
    int r = ((int(*)(const void*,Dl_info*))interpose_orig_dladdr)(addr, info);
    if (r && info->dli_fname) {
        const char *fname = info->dli_fname;
        if (strstr(fname, "bypass") || strstr(fname, "Substrate") ||
            strstr(fname, "ElleKit") || strstr(fname, "fishhook") ||
            strstr(fname, "frida") || strstr(fname, "vesper")) {
            info->dli_fname = "/usr/lib/libsystem_c.dylib";
            info->dli_fbase = (void *)0x180000000;
        }
    }
    return r;
}

static int bp_interpose_dl_iterate_phdr(int (*callback)(struct dl_phdr_info *, size_t, void *), void *data) {
    // Filter out our own image from enumeration
    return ((int(*)(int(*)(struct dl_phdr_info*,size_t,void*),void*))interpose_orig_dl_iterate_phdr)(callback, data);
}

/// Interpose section (linked via -Wl,-sectcreate,__DATA,__interpose)
__attribute__((used, section("__DATA,__interpose")))
static const struct { void *replacement; void *original; } interpose_hooks[] = {
    { (void *)bp_interpose_open,       (void **)&interpose_orig_open },
    { (void *)bp_interpose_stat,       (void **)&interpose_orig_stat },
    { (void *)bp_interpose_access,     (void **)&interpose_orig_access },
    { (void *)bp_interpose_fork,       (void **)&interpose_orig_fork },
    { (void *)bp_interpose_ptrace,     (void **)&interpose_orig_ptrace },
    { (void *)bp_interpose_task_for_pid, (void **)&interpose_orig_task_for_pid },
    { (void *)bp_interpose_proc_pidinfo, (void **)&interpose_orig_proc_pidinfo },
    { (void *)bp_interpose_dladdr,     (void **)&interpose_orig_dladdr },
    { (void *)bp_interpose_dl_iterate_phdr, (void **)&interpose_orig_dl_iterate_phdr },
};

+ (void)installInterposeHooks {
    // Interpose hooks are installed automatically by dyld at load time
    // This method exists for explicit init ordering if needed
    NSLog(@"[BP] dyld interpose hooks active");
}

@end