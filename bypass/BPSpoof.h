#ifndef BPSpoof_h
#define BPSpoof_h

// Hardened spoofing layer
void apply_sha256_hook(void);           // multi-algo: SHA256, SHA1, MD5
void apply_file_redirect_hooks(void);   // randomized path, extended hooks
void apply_anti_debug_hooks(void);      // comprehensive anti-debug/jailbreak
void applyCFunctionHooks(void);         // legacy alias

#endif