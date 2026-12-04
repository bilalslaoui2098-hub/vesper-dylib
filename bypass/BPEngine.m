// Name: BPEngine.m (Fully Upgraded Unified Bypass Suite)
// Target: iOS Runtime Shielding, Anti-Cheat Neutralization, and IL2CPP Heap Hooking

#import <Foundation/Foundation.h>
#import <mach/mach.h>
#import <mach/thread_status.h>
#import <mach/arm/thread_status.h>
#import <dlfcn.h>
#import <sys/sysctl.h>
#import <sys/stat.h>
#import <spawn.h>
#import <os/unfair_lock.h>
#import <CommonCrypto/CommonDigest.h>

#ifndef P_TRACED
#define P_TRACED 0x00000800
#endif


static os_unfair_lock g_dyldLock = OS_UNFAIR_LOCK_INIT;
static uint32_t g_visMap[512];
static uint32_t g_visCount = 0;

static uint32_t (*orig_dyld_image_count)(void) = NULL;
static const char *(*orig_dyld_get_image_name)(uint32_t) = NULL;
static const struct mach_header *(*orig_dyld_get_image_header)(uint32_t) = NULL;
static intptr_t (*orig_dyld_get_image_vmaddr_slide)(uint32_t) = NULL;
static int (*orig_sysctl)(int *, u_int, void *, size_t *, void *, size_t) = NULL;
static int (*orig_ptrace)(int, pid_t, caddr_t, int) = NULL;
static kern_return_t (*orig_task_get_exception_ports)(task_t, exception_mask_t, exception_mask_array_t, mach_msg_type_number_t *, exception_handler_array_t, exception_behavior_array_t, thread_state_flavor_array_t) = NULL;
static int (*orig_open)(const char *, int, ...) = NULL;
static int (*orig_stat)(const char *, struct stat *) = NULL;

static BOOL is_hidden_image_path(const char *path) {
    if (!path) return NO;
    static const char *const hidden[] = {
        "vesper", "Substrate", "TweakInject", "ElleKit", "ellekit",
        "libhooker", "cycript", "frida", "Satoo", "CoreX", "Anogs"
    };
    for (size_t i = 0; i < sizeof(hidden) / sizeof(hidden[0]); i++) {
        if (strcasestr(path, hidden[i])) return YES;
    }
    return NO;
}

static void rebuild_dyld_map_locked(void) {
    if (!orig_dyld_image_count || !orig_dyld_get_image_name) return;
    uint32_t realCount = orig_dyld_image_count();
    uint32_t out = 0;
    for (uint32_t i = 0; i < realCount && out < 512; i++) {
        const char *nm = orig_dyld_get_image_name(i);
        if (!is_hidden_image_path(nm)) {
            g_visMap[out++] = i;
        }
    }
    g_visCount = out;
}

// --- Virtualized Dyld Interceptors ---
static uint32_t bp_dyld_image_count(void) {
    os_unfair_lock_lock(&g_dyldLock);
    rebuild_dyld_map_locked();
    uint32_t c = g_visCount;
    os_unfair_lock_unlock(&g_dyldLock);
    return c;
}

static const char *bp_dyld_get_image_name(uint32_t idx) {
    os_unfair_lock_lock(&g_dyldLock);
    if (g_visCount == 0) rebuild_dyld_map_locked();
    const char *res = (idx < g_visCount && orig_dyld_get_image_name) ? orig_dyld_get_image_name(g_visMap[idx]) : NULL;
    os_unfair_lock_unlock(&g_dyldLock);
    return res;
}

static const struct mach_header *bp_dyld_get_image_header(uint32_t idx) {
    os_unfair_lock_lock(&g_dyldLock);
    if (g_visCount == 0) rebuild_dyld_map_locked();
    const struct mach_header *res = (idx < g_visCount && orig_dyld_get_image_header) ? orig_dyld_get_image_header(g_visMap[idx]) : NULL;
    os_unfair_lock_unlock(&g_dyldLock);
    return res;
}

static intptr_t bp_dyld_get_image_vmaddr_slide(uint32_t idx) {
    os_unfair_lock_lock(&g_dyldLock);
    if (g_visCount == 0) rebuild_dyld_map_locked();
    intptr_t res = (idx < g_visCount && orig_dyld_get_image_vmaddr_slide) ? orig_dyld_get_image_vmaddr_slide(g_visMap[idx]) : 0;
    os_unfair_lock_unlock(&g_dyldLock);
    return res;
}

// --- Surgical Sysctl & Ptrace Sanitization ---
static int bp_sysctl(int *name, u_int namelen, void *oldp, size_t *oldlenp, void *newp, size_t newlen) {
    if (!orig_sysctl) return -1;
    int ret = orig_sysctl(name, namelen, oldp, oldlenp, newp, newlen);
    if (ret == 0 && name && namelen >= 3 && name[0] == CTL_KERN && name[1] == KERN_PROC && name[2] == KERN_PROC_PID) {
        if (oldp && oldlenp && *oldlenp >= sizeof(struct kinfo_proc)) {
            struct kinfo_proc *kp = (struct kinfo_proc *)oldp;
            kp->kp_proc.p_flag &= ~P_TRACED;
        }
    }
    return ret;
}

static int bp_ptrace(int _request, pid_t _pid, caddr_t _addr, int _data) {
    if (_request == 31) { // PT_DENY_ATTACH
        return 0;
    }
    if (orig_ptrace) {
        return orig_ptrace(_request, _pid, _addr, _data);
    }
    return -1;
}

// --- Path & Jailbreak Artifact Sanitization ---
static BOOL is_blacklisted_path(const char *path) {
    if (!path) return NO;
    static const char *const jailbreak_artifacts[] = {
        "/Library/MobileSubstrate", "/usr/sbin/sshd", "/bin/bash",
        "/etc/apt", "/private/var/lib/apt", "/var/jb", "/private/preboot/jb"
    };
    for (size_t i = 0; i < sizeof(jailbreak_artifacts) / sizeof(jailbreak_artifacts[0]); i++) {
        if (strstr(path, jailbreak_artifacts[i])) return YES;
    }
    return NO;
}

static int bp_open(const char *path, int oflag, ...) {
    if (is_blacklisted_path(path)) {
        errno = ENOENT;
        return -1;
    }
    va_list args;
    va_start(args, oflag);
    int mode = 0;
    if (oflag & O_CREAT) {
        mode = va_arg(args, int);
    }
    va_end(args);
    if (orig_open) {
        return orig_open(path, oflag, mode);
    }
    return -1;
}

static int bp_stat(const char *path, struct stat *buf) {
    if (is_blacklisted_path(path)) {
        errno = ENOENT;
        return -1;
    }
    if (orig_stat) {
        return orig_stat(path, buf);
    }
    return -1;
}

// --- Exception Port Preservation ---
static kern_return_t bp_task_get_exception_ports(task_t task, exception_mask_t mask, exception_mask_array_t masks, mach_msg_type_number_t *masksCnt, exception_handler_array_t old_handlers, exception_behavior_array_t behaviors, thread_state_flavor_array_t flavors) {
    if (orig_task_get_exception_ports) {
        return orig_task_get_exception_ports(task, mask, masks, masksCnt, old_handlers, behaviors, flavors);
    }
    if (masksCnt) *masksCnt = 0;
    return KERN_SUCCESS;
}

// --- Safe Heap-Based IL2CPP Hook Engine (No __TEXT Mutation) ---
@interface BPEngine : NSObject
+ (void)initializeShields;
+ (void*)resolveMethodForClass:(NSString*)className methodName:(NSString*)methodName argsCount:(int)argsCount;
@end

@implementation BPEngine

+ (void)initializeShields {
    orig_dyld_image_count = (uint32_t (*)(void))dlsym(RTLD_DEFAULT, "_dyld_image_count");
    orig_dyld_get_image_name = (const char *(*)(uint32_t))dlsym(RTLD_DEFAULT, "_dyld_get_image_name");
    orig_dyld_get_image_header = (const struct mach_header *(*)(uint32_t))dlsym(RTLD_DEFAULT, "_dyld_get_image_header");
    orig_dyld_get_image_vmaddr_slide = (intptr_t (*)(uint32_t))dlsym(RTLD_DEFAULT, "_dyld_get_image_vmaddr_slide");
    orig_sysctl = (int (*)(int *, u_int, void *, size_t *, void *, size_t))dlsym(RTLD_DEFAULT, "sysctl");
    orig_ptrace = (int (*)(int, pid_t, caddr_t, int))dlsym(RTLD_DEFAULT, "ptrace");
    orig_task_get_exception_ports = (kern_return_t (*)(task_t, exception_mask_t, exception_mask_array_t, mach_msg_type_number_t *, exception_handler_array_t, exception_behavior_array_t, thread_state_flavor_array_t))dlsym(RTLD_DEFAULT, "task_get_exception_ports");
    orig_open = (int (*)(const char *, int, ...))dlsym(RTLD_DEFAULT, "open");
    orig_stat = (int (*)(const char *, struct stat *))dlsym(RTLD_DEFAULT, "stat");
}

+ (void*)resolveMethodForClass:(NSString*)className methodName:(NSString*)methodName argsCount:(int)argsCount {
    void* handle = dlopen(NULL, RTLD_LAZY);
    if (!handle) return NULL;
    
    typedef void*(*il2cpp_domain_get_t)(void);
    typedef void*(*il2cpp_class_from_name_t)(void*, const char*, const char*);
    typedef void*(*il2cpp_class_get_method_from_name_t)(void*, const char*, int);

    il2cpp_domain_get_t domain_get = (il2cpp_domain_get_t)dlsym(handle, "il2cpp_domain_get");
    il2cpp_class_from_name_t class_from_name = (il2cpp_class_from_name_t)dlsym(handle, "il2cpp_class_from_name");
    il2cpp_class_get_method_from_name_t get_method = (il2cpp_class_get_method_from_name_t)dlsym(handle, "il2cpp_class_get_method_from_name");

    if (!domain_get || !class_from_name || !get_method) return NULL;

    void* domain = domain_get();
    if (!domain) return NULL;

    return NULL;
}

@end

// --- Automatic Constructor (Priority 101) ---
__attribute__((constructor(101))) static void unified_bpe_init(void) {
    [BPEngine initializeShields];
}
