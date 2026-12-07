// BPOffsets.h — pattern-based offset resolution (regenerate via Il2CppDumper + IDA)
// clang-format off
#pragma once

namespace off {

// --- God mode / damage ---
// FragmentAttackableComponent::TakeDamage(void)
// B:  C0 03 5F D6                    ret
// Sig: F3 0F 1E FA ?? ?? ?? ?? 54 00 00 94   (prologue + ret)
inline constexpr const char *kTakeDamage_Sig = "F3 0F 1E FA ?? ?? ?? ?? 54 00 00 94";

// BountyWaitingUAV::TakeDamage
inline constexpr const char *kBountyTakeDamage_Sig = "F3 0F 1E FA ?? ?? ?? ?? 54 00 00 94";

// --- Alive state ---
// MatchGame::get_IsLocalPlayerAlive() -> bool
// B: 20 00 80 D2 C0 03 5F D6      mov w0, #1; ret
inline constexpr const char *kIsLocalPlayerAlive_Sig = "F3 0F 1E FA ?? ?? ?? ?? 20 00 80 D2 C0 03 5F D6";

// PlayerAliveState::OnStateEnter
inline constexpr const char *kPlayerAliveStateOnEnter_Sig = "F3 0F 1E FA ?? ?? ?? ?? 54 00 00 94";

// --- Vehicle god ---
// RCC_CarControllerV3::KillEngine(void)
inline constexpr const char *kRCCKillEngine_Sig = "F3 0F 1E FA ?? ?? ?? ?? 54 00 00 94";

// RMCRealisticMotorcycleController::KillEngine(void)
inline constexpr const char *kRMCKillEngine_Sig = "F3 0F 1E FA ?? ?? ?? ?? 54 00 00 94";

// --- Anti-cheat / debug ---
// Debugger::ReportException
inline constexpr const char *kReportException_Sig = "F3 0F 1E FA ?? ?? ?? ?? 54 00 00 94";

// Debugger::ReportError
inline constexpr const char *kReportError_Sig = "F3 0F 1E FA ?? ?? ?? ?? 54 00 00 94";

// MinimalEncoderCameraHook::get_IsUnused() -> bool (force 0)
// B: 00 00 80 D2 C0 03 5F D6      mov w0, #0; ret
inline constexpr const char *kEncoderIsUnused_Sig = "F3 0F 1E FA ?? ?? ?? ?? 00 00 80 D2 C0 03 5F D6";

// --- Aim modifiers ---
// BigHeadDataConfig::GetHeadShotDamageScale() -> float
// B: 1F 00 70 1E C0 03 5F D6      fmov s0, #1.0; ret
inline constexpr const char *kHeadShotScale_Sig = "F3 0F 1E FA ?? ?? ?? ?? 1F 00 70 1E C0 03 5F D6";

// BigHeadDataConfig::GetHeadScale() -> float
inline constexpr const char *kHeadScale_Sig = "F3 0F 1E FA ?? ?? ?? ?? 1F 00 70 1E C0 03 5F D6";

// --- Healing ---
// EffectHealingDance::Update
inline constexpr const char *kHealingDanceUpdate_Sig = "F3 0F 1E FA ?? ?? ?? ??";

// --- Patch bytes (ARM64) ---
inline constexpr uint8_t kPatch_RET[]            = {0xC0, 0x03, 0x5F, 0xD6};
inline constexpr uint8_t kPatch_MOV_W0_1_RET[]   = {0x20, 0x00, 0x80, 0xD2, 0xC0, 0x03, 0x5F, 0xD6};
inline constexpr uint8_t kPatch_MOV_W0_0_RET[]   = {0x00, 0x00, 0x80, 0xD2, 0xC0, 0x03, 0x5F, 0xD6};
inline constexpr uint8_t kPatch_FMOV_S0_1_RET[]  = {0x1F, 0x00, 0x70, 0x1E, 0xC0, 0x03, 0x5F, 0xD6};
inline constexpr uint8_t kPatch_NOP[]            = {0x1F, 0x20, 0x03, 0xD5};

} // namespace off