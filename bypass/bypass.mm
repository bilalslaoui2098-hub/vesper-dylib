// bypass.mm — high-level entry point
// C++ only, no Objective-C runtime.
// Loads functions from vesper_bypass.dylib via dlsym / extern "C".

#include <dlfcn.h>
#include <cstdint>
#include <cstddef>
#include <cstdio>
#include <cstdlib>

int main(int argc, char *argv[]) {
    (void)argc;
    (void)argv;

    // Load the dylib
    void *handle = dlopen("./vesper_bypass.dylib", RTLD_NOW);
    if (!handle) {
        const char *error = dlerror();
        std::fprintf(
            stderr,
            "Failed to load vesper_bypass.dylib: %s\n",
            error ? error : "unknown error"
        );
        return 1;
    }

    // Clear any previous dlsym error
    dlerror();

    // Function pointer types
    using resolve_va_t = std::uint64_t (*)(const char *);
    using patch_address_t = bool (*)(
        std::uint64_t,
        const std::uint8_t *,
        std::size_t
    );
    using patch_sig_t = bool (*)(
        const char *,
        const std::uint8_t *,
        std::size_t
    );
    using verify_text_t = bool (*)();
    using verify_self_t = bool (*)();
    using pac_sign_ia_t = std::uint64_t (*)(std::uint64_t, std::uint64_t);
    using pac_sign_ib_t = std::uint64_t (*)(std::uint64_t, std::uint64_t);
    using pac_auth_ia_t = std::uint64_t (*)(std::uint64_t, std::uint64_t);
    using pac_auth_ib_t = std::uint64_t (*)(std::uint64_t, std::uint64_t);
    using pac_strip_t = std::uint64_t (*)(std::uint64_t);
    using pac_enforced_t = bool (*)();
    using main_base_t = std::uint64_t (*)();
    using text_crc_t = std::uint32_t (*)();

    // Resolve functions
    auto resolve_va = reinterpret_cast<resolve_va_t>(
        dlsym(handle, "bp_resolve_va")
    );
    auto patch_address = reinterpret_cast<patch_address_t>(
        dlsym(handle, "bp_patch_address")
    );
    auto patch_sig = reinterpret_cast<patch_sig_t>(
        dlsym(handle, "bp_patch_sig")
    );
    auto verify_text = reinterpret_cast<verify_text_t>(
        dlsym(handle, "bp_verify_text_integrity")
    );
    auto verify_self = reinterpret_cast<verify_self_t>(
        dlsym(handle, "bp_verify_self_integrity")
    );
    auto pac_sign_ia = reinterpret_cast<pac_sign_ia_t>(
        dlsym(handle, "bp_pac_sign_ia")
    );
    auto pac_sign_ib = reinterpret_cast<pac_sign_ib_t>(
        dlsym(handle, "bp_pac_sign_ib")
    );
    auto pac_auth_ia = reinterpret_cast<pac_auth_ia_t>(
        dlsym(handle, "bp_pac_auth_ia")
    );
    auto pac_auth_ib = reinterpret_cast<pac_auth_ib_t>(
        dlsym(handle, "bp_pac_auth_ib")
    );
    auto pac_strip = reinterpret_cast<pac_strip_t>(
        dlsym(handle, "bp_pac_strip")
    );
    auto pac_enforced = reinterpret_cast<pac_enforced_t>(
        dlsym(handle, "bp_pac_enforced_status")
    );
    auto main_base = reinterpret_cast<main_base_t>(
        dlsym(handle, "bp_main_image_base")
    );
    auto text_crc = reinterpret_cast<text_crc_t>(
        dlsym(handle, "bp_text_crc32")
    );

    const char *resolve_error = dlerror();
    if (resolve_error != nullptr) {
        std::fprintf(
            stderr,
            "Failed to resolve dylib functions: %s\n",
            resolve_error
        );
        dlclose(handle);
        return 1;
    }

    if (!resolve_va ||
        !patch_address ||
        !patch_sig ||
        !verify_text ||
        !verify_self ||
        !pac_sign_ia ||
        !pac_sign_ib ||
        !pac_auth_ia ||
        !pac_auth_ib ||
        !pac_strip ||
        !pac_enforced ||
        !main_base ||
        !text_crc) {
        std::fprintf(
            stderr,
            "One or more required dylib functions are missing\n"
        );
        dlclose(handle);
        return 1;
    }

    /*
     * Example usage:

     const char *signature =
         "F3 0F 1E FA ?? ?? ?? ?? 54 00 00 94";

     std::uint64_t va = resolve_va(signature);

     const std::uint8_t patch_bytes[] = {
         0xC0,
         0x03,
         0x5F,
         0xD6
     };

     bool patch_ok = patch_address(
         va,
         patch_bytes,
         sizeof(patch_bytes)
     );

     bool text_ok = verify_text();
     bool self_ok = verify_self();

     std::uint64_t signed_ptr = pac_sign_ia(
         0x12345678,
         0xABCD
     );

     bool enforced = pac_enforced();
     std::uint64_t image_base = main_base();
     std::uint32_t crc = text_crc();

     (void)patch_ok;
     (void)text_ok;
     (void)self_ok;
     (void)signed_ptr;
     (void)enforced;
     (void)image_base;
     (void)crc;
    */

    std::printf("v1.0 — C++ dylib interop loaded OK\n");

    dlclose(handle);
    return 0;
}
