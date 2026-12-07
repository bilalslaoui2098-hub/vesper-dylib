// bypass.mm — high-level entry point (C++ only, no ObjC runtime)
// Load functions from vesper_bypass.dylib via dlsym / extern "C"
// Compile: clang++ -arch arm64e -o bypass bypass.mm -ldl

#include <dlfcn.h>
#include <cstdio>
#include <cstdlib>

int main(int argc, char *argv[]) {
    // Load the dylib
    void *handle = dlopen("./vesper_bypass.dylib", RTLD_NOW);
    if (!handle) {
        fprintf(stderr, "Failed to load vesper_bypass.dylib: %s\n", dlerror());
        return 1;
    }

    // Resolve functions
    typedef uint64_t (*resolve_va_t)(const char *);
    typedef bool (*patch_address_t)(uint64_t, const uint8_t *, size_t);
    typedef bool (*patch_sig_t)(const char *, const uint8_t *, size_t);
    typedef bool (*verify_text_t)();
    typedef bool (*verify_self_t)();
    typedef uint64_t (*pac_sign_ia_t)(uint64_t, uint64_t);
    typedef uint64_t (*pac_sign_ib_t)(uint64_t, uint64_t);
    typedef uint64_t (*pac_auth_ia_t)(uint64_t, uint64_t);
    typedef uint64_t (*pac_auth_ib_t)(uint64_t, uint64_t);
    typedef uint64_t (*pac_strip_t)(uint64_t);
    typedef bool (*pac_enforced_t)();
    typedef uint64_t (*main_base_t)();
    typedef uint32_t (*text_crc_t)();

    resolve_va_t resolve_va = (resolve_va_t)dlsym(handle, "bp_resolve_va");
    patch_address_t patch_address = (patch_address_t)dlsym(handle, "bp_patch_address");
    patch_sig_t patch_sig = (patch_sig_t)dlsym(handle, "bp_patch_sig");
    verify_text_t verify_text = (verify_text_t)dlsym(handle, "bp_verify_text_integrity");
    verify_self_t verify_self = (verify_self_t)dlsym(handle, "bp_verify_self_integrity");
    pac_sign_ia_t pac_sign_ia = (pac_sign_ia_t)dlsym(handle, "bp_pac_sign_ia");
    pac_sign_ib_t pac_sign_ib = (pac_sign_ib_t)dlsym(handle, "bp_pac_sign_ib");
    pac_auth_ia_t pac_auth_ia = (pac_auth_ia_t)dlsym(handle, "bp_pac_auth_ia");
    pac_auth_ib_t pac_auth_ib = (pac_auth_ib_t)dlsym(handle, "bp_pac_auth_ib");
    pac_strip_t pac_strip = (pac_strip_t)dlsym(handle, "bp_pac_strip");
    pac_enforced_t pac_enforced = (pac_enforced_t)dlsym(handle, "bp_pac_enforced_status");
    main_base_t main_base = (main_base_t)dlsym(handle, "bp_main_image_base");
    text_crc_t text_crc = (text_crc_t)dlsym(handle, "bp_text_crc32");

    if (!resolve_va || !patch_address || !patch_sig || !verify_text || !verify_self ||
        !pac_sign_ia || !pac_sign_ib || !pac_auth_ia || !pac_auth_ib || !pac_strip ||
        !pac_enforced || !main_base || !text_crc) {
        fprintf(stderr, "Failed to resolve all dylib functions: %s\n", dlerror());
        dlclose(handle);
        return 1;
    }

    // Example usage:
    // uint64_t va = resolve_va("F3 0F 1E FA ?? ?? ?? ?? 54 00 00 94");
    // bool ok = patch_address(va, (uint8_t[]){0xC0, 0x03, 0x5F, 0xD6}, 4);
    // bool text_ok = verify_text();
    // bool self_ok = verify_self();
    // uint64_t signed_ptr = pac_sign_ia(0x12345678, 0xABCD);
    // bool enforced = pac_enforced();

    printf("v1.0 — C++ dylib interop loaded OK\n");
    dlclose(handle);
    return 0;
}