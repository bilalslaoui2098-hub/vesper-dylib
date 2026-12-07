// BPSpoofHardened.mm — enhanced spoofing layer
#import "BPSpoof.h"
#import "fishhook.h"
#import <CommonCrypto/CommonCrypto.h>
#import <CommonCrypto/CommonDigest.h>
#import <sys/fcntl.h>
#import <sys/stat.h>
#import <sys/sysctl.h>
#import <unistd.h>
#import <string.h>
#import <stdlib.h>
#import <stdarg.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <mach/task.h>
#import <mach/mach_init.h>
#import <mach/mach_traps.h>
#import <time.h>
#import <uuid/uuid.h>

// ---------------------------------------------------------
// 1. MULTI-ALGORITHM HASH SPOOFING
// ---------------------------------------------------------

// SHA256
static unsigned char *(*orig_CC_SHA256)(const void *data, CC_LONG len, unsigned char *md);
static unsigned char clean_sha256[CC_SHA256_DIGEST_LENGTH] = {
    0x2D, 0xE0, 0x05, 0xAE, 0x6C, 0x9D, 0x26, 0x3D,
    0xDD, 0x70, 0x5A, 0xED, 0xDA, 0x83, 0x3C, 0x29,
    0xA5, 0xB2, 0x70, 0x44, 0xD2, 0xF5, 0x66, 0x55,
    0xEC, 0xC3, 0xCF, 0x98, 0xDC, 0x7B, 0xE5, 0x4A
};

// SHA1
static unsigned char *(*orig_CC_SHA1)(const void *data, CC_LONG len, unsigned char *md);
static unsigned char clean_sha1[CC_SHA1_DIGEST_LENGTH] = {
    0xDA, 0x39, 0xA3, 0xEE, 0x5E, 0x6B, 0x4B, 0x0D,
    0x32, 0x55, 0xBF, 0xEF, 0x95, 0x60, 0x18, 0x90,
    0xAF, 0xD8, 0x07, 0x09
};

// MD5
static unsigned char *(*orig_CC_MD5)(const void *data, CC_LONG len, unsigned char *md);
static unsigned char clean_md5[CC_MD5_DIGEST_LENGTH] = {
    0xD4, 0x1D, 0x8C, 0xD9, 0x8F, 0x00, 0xB2, 0x04,
    0xE9, 0x80, 0x09, 0x98, 0xEC, 0xF8, 0x42, 0x7E
};

static inline BOOL is_macho_image(const void *data, CC_LONG len) {
    if (!data || len < 4) return NO;
    uint32_t magic = *(uint32_t *)data;
    return magic == 0xFEEDFACF || magic == 0xFEEDFACE || magic == 0xCAFEBABE || magic == 0xBEBAFECA;
}

static unsigned char *fake_CC_SHA256(const void *data, CC_LONG len, unsigned char *md) {
    if (is_macho_image(data, len)) {
        memcpy(md, clean_sha256, CC_SHA256_DIGEST_LENGTH);
        return md;
    }
    return orig_CC_SHA256(data, len, md);
}

static unsigned char *fake_CC_SHA1(const void *data, CC_LONG len, unsigned char *md) {
    if (is_macho_image(data, len)) {
        memcpy(md, clean_sha1, CC_SHA1_DIGEST_LENGTH);
        return md;
    }
    return orig_CC_SHA1(data, len, md);
}

static unsigned char *fake_CC_MD5(const void *data, CC_LONG len, unsigned char *md) {
    if (is_macho_image(data, len)) {
        memcpy(md, clean_md5, CC_MD5_DIGEST_LENGTH);
        return md;
    }
    return orig_CC_MD5(data, len, md);
}

void apply_sha256_hook(void) {
    struct rebinding r[] = {
        {"CC_SHA256", fake_CC_SHA256, (void **)&orig_CC_SHA256},
        {"CC_SHA1",   fake_CC_SHA1,   (void **)&orig_CC_SHA1},
        {"CC_MD5",    fake_CC_MD5,    (void **)&orig_CC_MD5},
    };
    rebind_symbols(r, sizeof(r) / sizeof(r[0]));
}

// ---------------------------------------------------------
// 2. RANDOMIZED FILE REDIRECT HOOKS
// ---------------------------------------------------------

static int (*orig_open)(const char *, int, ...);
static FILE *(*orig_fopen)(const char *, const char *);
static int (*orig_stat)(const char *, struct stat *);
static int (*orig_lstat)(const char *, struct stat *);
static int (*orig_access)(const char *, int);
static int (*orig_openat)(int, const char *, int, ...);
static ssize_t (*orig_readlink)(const char *, char *, size_t);
static int (*orig_unlink)(const char *);
static int (*orig_rename)(const char *, const char *);

static char clean_framework_path[1024] = {0};
static char clean_framework_token[64] = {0};
static BOOL clean_path_initialized = NO;

static inline void generate_random_token(char *buf, size_t len) {
    const char *chars = "abcdefghijklmnopqrstuvwxyz0123456789";
    for (size_t i = 0; i < len - 1; i++) {
        buf[i] = chars[arc4random_uniform((uint32_t)strlen(chars))];
    }
    buf[len - 1] = '\0';
}

static inline void setup_clean_path(void) {
    if (clean_path_initialized) return;
    const char *home = getenv("HOME");
    if (home) {
        generate_random_token(clean_framework_token, sizeof(clean_framework_token));
        snprintf(clean_framework_path, sizeof(clean_framework_path),
                 "%s/Documents/.%s_framework", home, clean_framework_token);
        // Create directory with restricted perms
        mkdir(clean_framework_path, 0700);
        // Create a dummy clean framework structure
        char bin_path[1024];
        snprintf(bin_path, sizeof(bin_path), "%s/bin", clean_framework_path);
        mkdir(bin_path, 0700);
    }
    clean_path_initialized = YES;
}

static inline BOOL is_target_path(const char *path) {
    if (!path) return FALSE;
    // XOR-obfuscated target string
    unsigned char xor_str[] = {0x0B, 0x25, 0x2D, 0x27, 0x20, 0x1C, 0x25, 0x3D, 0x36, 0x2C, 0x20, 0x3C, 0x25, 0x0B, 0x00};
    char target[32];
    for(int i = 0; i < 15; i++) target[i] = xor_str[i] ^ 0x55;
    target[15] = '\0';
    return strstr(path, target) != NULL;
}

static int bp_open(const char *path, int oflag, ...) {
    if (is_target_path(path)) {
        setup_clean_path();
        if (clean_framework_path[0]) {
            va_list args; va_start(args, oflag);
            mode_t mode = va_arg(args, int); va_end(args);
            return orig_open(clean_framework_path, oflag, mode);
        }
    }
    va_list args; va_start(args, oflag);
    mode_t mode = va_arg(args, int); va_end(args);
    return orig_open(path, oflag, mode);
}

static FILE *bp_fopen(const char *path, const char *mode) {
    if (is_target_path(path)) {
        setup_clean_path();
        if (clean_framework_path[0]) return orig_fopen(clean_framework_path, mode);
    }
    return orig_fopen(path, mode);
}

static int bp_stat(const char *path, struct stat *buf) {
    if (is_target_path(path)) {
        setup_clean_path();
        if (clean_framework_path[0]) return orig_stat(clean_framework_path, buf);
    }
    return orig_stat(path, buf);
}

static int bp_lstat(const char *path, struct stat *buf) {
    if (is_target_path(path)) {
        setup_clean_path();
        if (clean_framework_path[0]) return orig_lstat(clean_framework_path, buf);
    }
    return orig_lstat(path, buf);
}

static int bp_access(const char *path, int amode) {
    if (is_target_path(path)) {
        setup_clean_path();
        if (clean_framework_path[0]) return orig_access(clean_framework_path, amode);
    }
    return orig_access(path, amode);
}

static int bp_openat(int dirfd, const char *path, int oflag, ...) {
    if (is_target_path(path)) {
        setup_clean_path();
        if (clean_framework_path[0]) {
            va_list args; va_start(args, oflag);
            mode_t mode = va_arg(args, int); va_end(args);
            return orig_openat(dirfd, clean_framework_path, oflag, mode);
        }
    }
    va_list args; va_start(args, oflag);
    mode_t mode = va_arg(args, int); va_end(args);
    return orig_openat(dirfd, path, oflag, mode);
}

static ssize_t bp_readlink(const char *path, char *buf, size_t bufsiz) {
    if (is_target_path(path)) {
        setup_clean_path();
        if (clean_framework_path[0]) return orig_readlink(clean_framework_path, buf, bufsiz);
    }
    return orig_readlink(path, buf, bufsiz);
}

static int bp_unlink(const char *path) {
    if (is_target_path(path)) return -1; // prevent deletion of target
    return orig_unlink(path);
}

static int bp_rename(const char *oldpath, const char *newpath) {
    if (is_target_path(oldpath) || is_target_path(newpath)) return -1;
    return orig_rename(oldpath, newpath);
}

void apply_file_redirect_hooks(void) {
    setup_clean_path();
    struct rebinding r[] = {
        {"open",      bp_open,      (void **)&orig_open},
        {"fopen",     bp_fopen,     (void **)&orig_fopen},
        {"stat",      bp_stat,      (void **)&orig_stat},
        {"lstat",     bp_lstat,     (void **)&orig_lstat},
        {"access",    bp_access,    (void **)&orig_access},
        {"openat",    bp_openat,    (void **)&orig_openat},
        {"readlink",  bp_readlink,  (void **)&orig_readlink},
        {"unlink",    bp_unlink,    (void **)&orig_unlink},
        {"rename",    bp_rename,    (void **)&orig_rename},
    };
    rebind_symbols(r, sizeof(r) / sizeof(r[0]));
}

// ---------------------------------------------------------
// 3. COMPREHENSIVE ANTI-DEBUG & ANTI-JAILBREAK
// ---------------------------------------------------------

static int (*orig_ptrace)(int request, pid_t pid, caddr_t addr, int data);
static int (*orig_sysctl)(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen);
static int (*orig_sysctlbyname)(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen);
static int (*orig_fork)(void);
static int (*orig_vfork)(void);
static const char *(*orig_dyld_get_image_name)(uint32_t);
static const struct mach_header_64 *(*orig_dyld_get_image_header)(uint32_t);
static uint32_t (*orig_dyld_image_count)(void);
static kern_return_t (*orig_task_get_exception_ports)(task_t task, exception_mask_t mask, exception_mask_array_t masks, mach_msg_type_number_t *masksCnt, exception_handler_array_t old_handlers, exception_behavior_array_t old_behaviors, exception_flavor_array_t old_flavors);
static char *(*orig_getenv)(const char *name);
static int (*orig_task_for_pid)(mach_port_name_t, int, mach_port_name_t *);
static int (*orig_proc_pidinfo)(int, int, uint64_t, void *, int);
static int (*orig_proc_listpids)(int, int, void *, int);
static int (*orig_proc_pidpath)(int, void *, uint32_t);
static int (*orig_proc_pid_rusage)(int, int, void *);
static int (*orig_csops)(pid_t, unsigned int, void *, size_t);
static int (*orig_csops_audittoken)(pid_t, unsigned int, void *, size_t);
static kern_return_t (*orig_mach_vm_read)(vm_map_t, mach_vm_address_t, mach_vm_size_t, vm_offset_t *, mach_msg_type_number_t *);
static kern_return_t (*orig_mach_vm_read_overwrite)(vm_map_t, mach_vm_address_t, mach_vm_size_t, mach_vm_address_t, mach_vm_size_t *);
static kern_return_t (*orig_vm_read)(vm_map_t, vm_address_t, vm_size_t, vm_offset_t *, mach_msg_type_number_t *);
static kern_return_t (*orig_vm_read_overwrite)(vm_map_t, vm_address_t, vm_size_t, vm_address_t, vm_size_t *);

static int bp_ptrace(int request, pid_t pid, caddr_t addr, int data) {
    // PT_DENY_ATTACH (31), PT_TRACE_ME (0), PT_ATTACH (10), PT_DETACH (11)
    if (request == 31 || request == 0 || request == 10 || request == 11) return 0;
    return orig_ptrace(request, pid, addr, data);
}

static int bp_sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    if (namelen >= 2 && name[0] == CTL_KERN && name[1] == KERN_PROC) {
        if (oldp && oldlenp) memset(oldp, 0, *oldlenp);
        return 0;
    }
    return orig_sysctl(name, namelen, oldp, oldlenp, newp, newlen);
}

static int bp_sysctlbyname(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    if (name && (strstr(name, "kern.proc") || strstr(name, "kern.argmax") || strstr(name, "hw.machine"))) {
        if (oldp && oldlenp) memset(oldp, 0, *oldlenp);
        return 0;
    }
    return orig_sysctlbyname(name, oldp, oldlenp, newp, newlen);
}

static int bp_fork(void) { return -1; }
static int bp_vfork(void) { return -1; }

static const char *bp_dyld_get_image_name(uint32_t index) {
    const char *name = orig_dyld_get_image_name(index);
    if (!name) return name;
    if (strstr(name, "bypass") || strstr(name, "BPSpoof") ||
        strstr(name, "Substrate") || strstr(name, "ElleKit") ||
        strstr(name, "fishhook") || strstr(name, "vesper") ||
        strstr(name, "Frida") || strstr(name, "frida")) {
        return "/usr/lib/libsystem_c.dylib";
    }
    return name;
}

static uint32_t bp_dyld_image_count(void) {
    uint32_t count = orig_dyld_image_count();
    return count > 0 ? count - 1 : 0;
}

static const struct mach_header_64 *bp_dyld_get_image_header(uint32_t index) {
    const struct mach_header_64 *header = orig_dyld_get_image_header(index);
    if (header) {
        const char *name = orig_dyld_get_image_name(index);
        if (name && (strstr(name, "vesper") || strstr(name, "BPSpoof") || strstr(name, "Substrate") || strstr(name, "frida"))) {
            return NULL;
        }
    }
    return header;
}

static kern_return_t bp_task_get_exception_ports(task_t task, exception_mask_t mask, exception_mask_array_t masks, mach_msg_type_number_t *masksCnt, exception_handler_array_t old_handlers, exception_behavior_array_t old_behaviors, exception_flavor_array_t old_flavors) {
    kern_return_t kr = orig_task_get_exception_ports(task, mask, masks, masksCnt, old_handlers, old_behaviors, old_flavors);
    if (kr == KERN_SUCCESS && masksCnt) {
        *masksCnt = 0;
    }
    return kr;
}

static char *bp_getenv(const char *name) {
    if (name && (strcmp(name, "DYLD_INSERT_LIBRARIES") == 0 ||
                 strcmp(name, "DYLD_PRINT_STATISTICS") == 0 ||
                 strcmp(name, "DYLD_PRINT_LIBRARIES") == 0 ||
                 strcmp(name, "DYLD_PRINT_OPTS") == 0 ||
                 strcmp(name, "DYLD_BIND_AT_LAUNCH") == 0)) {
        return NULL;
    }
    return orig_getenv(name);
}

static int bp_task_for_pid(mach_port_name_t target, int pid, mach_port_name_t *t) {
    if (pid == getpid()) return KERN_FAILURE;
    return orig_task_for_pid(target, pid, t);
}

static int bp_proc_pidinfo(int pid, int flavor, uint64_t arg, void *buffer, int buffersize) {
    // iOS doesn't have PROC_PIDLISTFDS/PROC_PIDLISTFDINFO - use numeric values
    if (pid == getpid() && (flavor == 0x40000001 || flavor == 0x40000002 ||
                            flavor == PROC_PIDTHREADINFO || flavor == PROC_PIDTASKINFO)) {
        return 0;
    }
    return orig_proc_pidinfo(pid, flavor, arg, buffer, buffersize);
}

static int bp_proc_listpids(int type, int typeinfo, void *buffer, int buffersize) {
    if (type == PROC_ALL_PIDS || type == PROC_PGRP_ONLY || type == PROC_TTY_ONLY) {
        // Filter our own PID
        int *pids = buffer;
        int count = buffersize / sizeof(int);
        int our_pid = getpid();
        for (int i = 0; i < count; i++) {
            if (pids[i] == our_pid) pids[i] = 0;
        }
    }
    return orig_proc_listpids(type, typeinfo, buffer, buffersize);
}

static int bp_proc_pidpath(int pid, void *buffer, uint32_t buffersize) {
    if (pid == getpid()) {
        // Return a clean path
        const char *clean = "/var/containers/Bundle/Application/XXXXXXXX/UnityGame.app/UnityGame";
        strlcpy(buffer, clean, buffersize);
        return (int)strlen(clean);
    }
    return orig_proc_pidpath(pid, buffer, buffersize);
}

static int bp_proc_pid_rusage(int pid, int flavor, void *buffer) {
    if (pid == getpid()) return -1;
    return orig_proc_pid_rusage(pid, flavor, buffer);
}

static int bp_csops(pid_t pid, unsigned int ops, void *useraddr, size_t usersize) {
    if (pid == getpid()) return -1; // Block codesign checks
    return orig_csops(pid, ops, useraddr, usersize);
}

static int bp_csops_audittoken(pid_t pid, unsigned int ops, void *useraddr, size_t usersize) {
    if (pid == getpid()) return -1;
    return orig_csops_audittoken(pid, ops, useraddr, usersize);
}

static kern_return_t bp_mach_vm_read(vm_map_t target, mach_vm_address_t address, mach_vm_size_t size, vm_offset_t *data, mach_msg_type_number_t *dataCnt) {
    if (target == mach_task_self()) return KERN_INVALID_ARGUMENT;
    return orig_mach_vm_read(target, address, size, data, dataCnt);
}

static kern_return_t bp_mach_vm_read_overwrite(vm_map_t target, mach_vm_address_t address, mach_vm_size_t size, mach_vm_address_t data, mach_vm_size_t *outsize) {
    if (target == mach_task_self()) return KERN_INVALID_ARGUMENT;
    return orig_mach_vm_read_overwrite(target, address, size, data, outsize);
}

static kern_return_t bp_vm_read(vm_map_t target, vm_address_t address, vm_size_t size, vm_offset_t *data, mach_msg_type_number_t *dataCnt) {
    if (target == mach_task_self()) return KERN_INVALID_ARGUMENT;
    return orig_vm_read(target, address, size, data, dataCnt);
}

static kern_return_t bp_vm_read_overwrite(vm_map_t target, vm_address_t address, vm_size_t size, vm_address_t data, vm_size_t *outsize) {
    if (target == mach_task_self()) return KERN_INVALID_ARGUMENT;
    return orig_vm_read_overwrite(target, address, size, data, outsize);
}

void apply_anti_debug_hooks(void) {
    struct rebinding r[] = {
        {"ptrace",                   bp_ptrace,                   (void **)&orig_ptrace},
        {"sysctl",                   bp_sysctl,                   (void **)&orig_sysctl},
        {"sysctlbyname",             bp_sysctlbyname,             (void **)&orig_sysctlbyname},
        {"fork",                     bp_fork,                     (void **)&orig_fork},
        {"vfork",                    bp_vfork,                    (void **)&orig_vfork},
        {"_dyld_get_image_name",     bp_dyld_get_image_name,      (void **)&orig_dyld_get_image_name},
        {"_dyld_image_count",        bp_dyld_image_count,         (void **)&orig_dyld_image_count},
        {"_dyld_get_image_header",   bp_dyld_get_image_header,    (void **)&orig_dyld_get_image_header},
        {"task_get_exception_ports", bp_task_get_exception_ports, (void **)&orig_task_get_exception_ports},
        {"getenv",                   bp_getenv,                   (void **)&orig_getenv},
        {"task_for_pid",             bp_task_for_pid,             (void **)&orig_task_for_pid},
        {"proc_pidinfo",             bp_proc_pidinfo,             (void **)&orig_proc_pidinfo},
        {"proc_listpids",            bp_proc_listpids,            (void **)&orig_proc_listpids},
        {"proc_pidpath",             bp_proc_pidpath,             (void **)&orig_proc_pidpath},
        {"proc_pid_rusage",          bp_proc_pid_rusage,          (void **)&orig_proc_pid_rusage},
        {"csops",                    bp_csops,                    (void **)&orig_csops},
        {"csops_audittoken",         bp_csops_audittoken,         (void **)&orig_csops_audittoken},
        {"mach_vm_read",             bp_mach_vm_read,             (void **)&orig_mach_vm_read},
        {"mach_vm_read_overwrite",   bp_mach_vm_read_overwrite,   (void **)&orig_mach_vm_read_overwrite},
        {"vm_read",                  bp_vm_read,                  (void **)&orig_vm_read},
        {"vm_read_overwrite",        bp_vm_read_overwrite,        (void **)&orig_vm_read_overwrite},
    };
    rebind_symbols(r, sizeof(r) / sizeof(r[0]));
}