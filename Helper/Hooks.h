Tycoon: updating offsets and regenerating header artifact.

```cpp
#import "vinhtran.hpp"
#import "loading.hxx"
#include <fstream>
#define FMT_HEADER_ONLY
#include "fmt/core.h"
#include <unordered_map>
#include <chrono>

struct COW_GamePlay_IHAAMHPPLMG_o {
 uint32_t NBPDJAAAFBH;
 uint32_t JEDDPHIHGKL;
 uint8_t IOICFFEKAIL;
 uint8_t PHAFNFOFFDB;
 uint64_t BNFAIDHEHOM;
};

typedef void* DamageInfo2_o;

monoList<float *> *LCLHHHKFCFP(void *Weapon, void *CAGCICACKCF, void *HFBDJJDICLN, bool LDGHPONPPNL, void* DamageInfo) {
    return ((monoList<float *> * (*)(void*,void*,void*,bool,void*))getRealOffset(0x1003C2E44))(Weapon, CAGCICACKCF, HFBDJJDICLN, LDGHPONPPNL, DamageInfo);
}

static int GetDamage(void *pthis) {
    return ((int (*)(void *))getRealOffset(0x10039D4F8))(pthis);
}

static void StartFiring(void *Player, void *WeaponOnHand) {
    void (*_StartFiring)(void *, void *) = (void (*)(void *, void *))getRealOffset(0x1054AB530);
    return _StartFiring(Player, WeaponOnHand);
}

static void StopFire1(void* Player, void* WeaponOnHand) {
    void(*_StopFire1)(void*, void*) = (void(*)(void*, void*))getRealOffset(0x1054ABA78);
    _StopFire1(Player, WeaponOnHand);
}

static void *GetWeaponOnHand1(void *local) {
    void *(*_GetWeaponOnHand1)(void *local) = (void *(*)(void *))getRealOffset(0x10542CBD4);
    return _GetWeaponOnHand1(local);
}

static int GetWeapon(void* enemy) {
    int (*GetWeapon)(void *player) = (int(*)(void *))getRealOffset(0x10302C5DC);
    return GetWeapon(enemy);
}

static void* get_HeadCollider(void *pthis) {
    return ((void* (*)(void *))getRealOffset(0x1054310FC))(pthis);
}

static void* get_gameObject(void *Pthis) {
    return ((void* (*)(void *))getRealOffset(0x109289468))(Pthis);
}

static void* GKHECDLGAJA(void *pthis, void* a1) {
    return ((void* (*)(void *,void *))getRealOffset(0x10499485C))(pthis, a1);
}

static void StartWholeBodyFiring(void* player, void* WeaponOnHand) {
    void(*_StartWholeBodyFiring)(void*, void*) = (void(*)(void*, void*))getRealOffset(ENCRYPTOFFSET("0x1054AB7D0"));
    return _StartWholeBodyFiring(player, WeaponOnHand);
}

static int32_t TakeDamage(void *_this, int32_t KOCMLPLOILD, COW_GamePlay_IHAAMHPPLMG_o HLJDHPGGODB, void* JIIJIFKKCCB, int32_t BOEIBGAABDL, Vector3 NJMFBKNHMBP, Vector3 DOBOBMFMKBJ, monoList<float *> *NBKBEBFNDBE, void* damagerWeaponDynamicInfo, uint32_t damagerVehicleID) {
    return ((int32_t (*)(void*, int32_t, COW_GamePlay_IHAAMHPPLMG_o, void*, int32_t, Vector3, Vector3, monoList<float *> *, void*, uint32_t))getRealOffset(0x104AC7E08))(_this, KOCMLPLOILD, HLJDHPGGODB, JIIJIFKKCCB, BOEIBGAABDL, NJMFBKNHMBP, DOBOBMFMKBJ, NBKBEBFNDBE, damagerWeaponDynamicInfo, damagerVehicleID);
}

COW_GamePlay_IHAAMHPPLMG_o GetplayerID(void *_this) {
    return ((COW_GamePlay_IHAAMHPPLMG_o (*)(void *))getRealOffset(0x105400B90))(_this);
}

static void SwapWeapon(void *player, int POFFNNMOOBM, bool GDKLMFLNNGM) {
    void (*_SwapWeapon)(void *player, int POFFNNMOOBM, bool GDKLMFLNNGM) = (void (*)(void *, int, bool))getRealOffset(ENCRYPTOFFSET("0x1054AEECC"));
    _SwapWeapon(player, POFFNNMOOBM, GDKLMFLNNGM);
}

bool AimKill = false;
bool SowDamage = true;
bool autochangeweapon = false;
bool POFFNNMOOBM = false;
int GDKLMFLNNGM = 0;

bool autotroca = false;
bool sID = false;
int tS = 0;
int weaponChangeCooldown = 1000;

bool istelekill = false;
bool isfly = false; 
float flySpeed = 5.0f;
float flyHeight = 10.0f;
float jumpForce = 2.0f;

extern bool isfly;
extern float flySpeed;
extern float flyHeight;

ImVec4 espv = ImVec4(0.0f, 1.0f, 0.0f, 1.0f); 
ImVec4 espi = ImVec4(1.0f, 0.0f, 0.0f, 1.0f); 
ImVec4 nameColor = ImVec4(1.0f, 1.0f, 1.0f, 1.0f); 
ImVec4 distanceColor = ImVec4(1.0f, 1.0f, 1.0f, 1.0f);

namespace Save {
    void* DamageInfo;
    clock_t AimDelay;
    int AimFPS = (1000000 / 15);
}

inline bool CustomCheckbox(const char* label, bool* v, ImVec4* color = nullptr) {
    if (color) {
        ImGui::PushStyleColor(ImGuiCol_CheckMark, *color);
        ImGui::PushStyleColor(ImGuiCol_FrameBg, ImVec4(color->x * 0.3f, color->y * 0.3f, color->z * 0.3f, color->w));
        ImGui::PushStyleColor(ImGuiCol_FrameBgHovered, ImVec4(color->x * 0.4f, color->y * 0.4f, color->z * 0.4f, color->w));
        ImGui::PushStyleColor(ImGuiCol_FrameBgActive, ImVec4(color->x * 0.5f, color->y * 0.5f, color->z * 0.5f, color->w));
    }
    bool result = ImGui::Checkbox(label, v);
    if (color) {
        ImGui::PopStyleColor(4);
    }
    return result;
}

inline void DrawCornerBox(ImDrawList* draw_list, ImVec2 min, ImVec2 max, ImU32 color, float thickness) {
    draw_list->AddRect(min, max, color, 0.0f, 0, thickness);
}

inline void DrawRoundBox(ImDrawList* draw_list, ImVec2 min, ImVec2 max, ImU32 color, float thickness) {
    draw_list->AddRect(min, max, color, 5.0f, 0, thickness);
}

static void Transform_INTERNAL_SetPosition(void *player, Vvector3 inn) {
    void (*_Transform_INTERNAL_SetPosition)(void *transform, Vvector3 in) = (void (*)(void *, Vvector3))getRealOffset(ENCRYPTOFFSET("0x10929B7F8"));
    _Transform_INTERNAL_SetPosition(player, inn);
}

struct Vars_t {
    float aimKillCooldown = 0.5f; 
    float minAimKillDistance = 5.0f; 
    float maxAimKillDistance = 100.0f; 
    int Target = {};
    bool SilentAim = false; 
    bool UpPlayerOne = false;
    bool Enable = {};
    bool AimbotEnable = {};
    bool Aimbot = {};
    float AimFov = 0.0f;
    bool ShowGhostButton = {};
    bool EnableGhost = {};
    bool NoRecoil = {};
    int AimCheck = {};
    int AimType = {};
    int AimWhen = {};
    bool isAimFov = {};
    int AimHitbox = 0; 
    const char* aimHitboxes[3] = {" Cabeça", " Pescoço", " Corpo"};
    const char* dir[4] = { " Automático", " Disparo", " Escopo", " Disparo + Escopo" };
    bool lines = {};
    bool Box = {};
    bool Outline = {};
    bool Name = {};
    bool Health = {};
    bool Distance = {};
    bool fovaimglow = {};
    bool circlepos = {};
    bool skeleton = {};
    bool OOF = {};
    bool counts = {};
    ImVec4 boxColor = ImVec4(1.0f, 0.0f, 0.0f, 0.8f);
    float AimSpeed = 9999.0f; 
    bool VisibleCheck = false; 
    bool IgnoreKnocked = false;
    bool espActive = true;     
    bool hidePanel = false;    
    int LineStyle = 0; 
    int NameStyle = 0; 
    int BoxStyle =  0;  
    int HealthPos = 0; 
    const char* healthPosOptions[2] = { " Esquerda", " Direita" };
    bool AutoTroca = {};
    bool TeleEnmy = {};
    bool Telekill = {};
    bool Telekillpro = {};
    bool ShowTeleVerticalButton = {};
    bool SmoothHorizontalTeleport = {};
    bool InstantHorizontalTeleport = {};
    float TeleportHorizontalSpeed = 5.0f;
    bool Underground = false; 
    bool UndergroundKill = false;
    bool ShowUndergroundButton = false;
    bool Masskill = {};
    bool UpPlayer = {};
    bool Guppy = {};
    bool campp = {};
    bool Ninjarun = {}; 
    bool Telegogo = {};
    bool enemycount = {};
    bool modDock = {};
    bool AutoFire = {};
    bool TeleportVertical = {};
    bool ghostcamera = {};
    bool aimkill = {};  
    bool fast = {};
    bool EnableSpeed = {};
    bool EnableTeleKill = {};
    bool ShowSpeedButton = {};
    bool ShowTeleKillButton = {};
    bool ShowFlyHackButton = {};
    bool ShowMovePlayerButton = {};
    bool ShowFastLandingButton = {};
    bool ShowMapFlyButton = {};
    bool AutoDamage = false;
    bool ShowWallHackButton = {};
    bool ShowJumpFlyButton = {};
    bool ShowTelegogoButton = {};
    float AutoDamageRange = 15.0f;
    float TeleEnmyDistance = 10.0f;
    float TeleportOffset = 1.4f;
    float MasskillDistance = 2.0f;
    float fovLineColor[4] = {1.0f, 1.0f, 1.0f, 1.0f};
    float targetDistance = 15.0f;
    float margin = 1.0f;
    bool flyNormalSpeed = {};
    bool flyHeightEnable = {};
    float flySpeed = 5.0f;
    float flyHeight = 5.0f;
    bool antiCatapult = false;
    bool moveplayer = false;
    float moveplayerSpeed = 0.1f;
    bool mapfly = false;
    float mapflySpeed = 6.0f;
} Vars;

class game_sdk_t {
public:
    void init();
    int (*GetHp)(void *player);
    bool (*get_IsCatapultFalling)(void *);
    void (*OnStopCatapultFalling)(void *);
    Vector3 (*get_AttackableCenterWS)(void* player);
    void* (*PlayerWeaponOnHand)(void* Player);
    Vector3 (*CameraPosition)(void* Player);
    void* (*PlayerTakeDamage)(void* Player, void* DamageInfo, void* DamagerWeaponDynamicInfo, void* CheckParams, uint DamagerVehicleID);
    void (*PlayerNetworkStartWholeBodyFiring)(void* Player, void* WeaponOnHand);
    void (*PlayerNetworkStopFire)(void* Player, void* WeaponOnHand);
    void* (*GameFacadeCurrentLocalPlayer)();
    Vector3 (*PlayerHeadPosition)(void* Player);
    void (*spofNick)(void* player, monoString* nick);
    void* (*GetWeaponOnHand)(void*);
    void (*StartWholeBodyFiring)(void*, void*);
    void* (*GetLocalPlayer_Facade)();
    void (*TakeDamage)(void*, void*);
    void *(*Curent_Match)();
    void *(*GetLocalPlayer)(void *Game);
    void *(*GetHeadPositions)(void *player);
    Vector3 (*get_position)(void *player);
    void *(*Component_GetTransform)(void *player);
    void *(*get_camera)();
    Vector3 (*WorldToScreenPoint)(void *, Vector3);
    bool (*get_isVisible)(void *player);
    bool (*get_isLocalTeam)(void *player);
    bool (*get_IsDieing)(void *player);
    int (*get_MaxHP)(void *player);
    Vector3 (*GetForward)(void *player);
    void (*set_aim)(void *player, Quaternion look);
    bool (*get_IsSighting)(void *player);
    bool (*get_IsFiring)(void *player);
    monoString *(*name)(void *player);
    void *(*_GetHeadPositions)(void *);
    void *(*_newHipMods)(void *);
    void *(*_GetLeftAnkleTF)(void *);
    void *(*_GetRightAnkleTF)(void *);
    void *(*_GetLeftToeTF)(void *);
    void *(*_GetRightToeTF)(void *);
    void *(*_getLeftHandTF)(void *);
    void *(*_getRightHandTF)(void *);
    void *(*_getLeftForeArmTF)(void *);
    void *(*_getRightForeArmTF)(void *);
};

game_sdk_t *game_sdk = new game_sdk_t();

void game_sdk_t::init() {
    this->get_IsCatapultFalling = (bool (*)(void *))getRealOffset(oxo("0x105133A20"));
    this->OnStopCatapultFalling = (void (*)(void *))getRealOffset(oxo("0x1051F2F78"));
    this->get_AttackableCenterWS = (Vector3(*)(void*))getRealOffset(oxo("0x105140EF0"));
    this->PlayerWeaponOnHand = (void*(*)(void*))getRealOffset(oxo("0x1051414FC"));
    this->CameraPosition = (Vector3(*)(void*))getRealOffset(oxo("0x105FE7D14"));
    this->PlayerTakeDamage = (void*(*)(void*,void*,void*,void*,uint))getRealOffset(oxo("0x105776F64"));
    this->PlayerNetworkStartWholeBodyFiring = (void(*)(void*,void*))getRealOffset(oxo("0x1057785D8"));
    this->PlayerNetworkStopFire = (void(*)(void*,void*))getRealOffset(oxo("0x105778CC8"));
    this->GameFacadeCurrentLocalPlayer = (void*(*)())getRealOffset(oxo("0x1012835E0"));
    this->PlayerHeadPosition = (Vector3(*)(void*))getRealOffset(oxo("0x1054C43D4"));
    this->spofNick = (void(*)(void*, monoString*))getRealOffset(oxo("0x105141C9C"));
    this->GetHp = (int (*)(void *))getRealOffset(oxo("0x1054A4CA4")); 
    this->Component_GetTransform = (void *(*)(void *))getRealOffset(oxo("0x109289418"));
    this->get_position = (Vector3(*)(void *))getRealOffset(oxo("0x10929B730"));
    this->Curent_Match = (void *(*)())getRealOffset(oxo("0x105997610"));   
    this->GetLocalPlayer = (void *(*)(void *))getRealOffset(oxo("0x105997AA4"));  
    this->GetHeadPositions = (void *(*)(void *))getRealOffset(oxo("0x1054C43D4"));  
    this->get_camera = (void *(*)())getRealOffset(oxo("0x10922F64C"));   
    this->WorldToScreenPoint = (Vector3(*)(void *, Vector3))getRealOffset(oxo("0x10922EFCC"));    
    this->get_isVisible = (bool (*)(void *))getRealOffset(oxo("0x10543737C"));    
    this->get_isLocalTeam = (bool (*)(void *))getRealOffset(oxo("0x105450FE4"));   
    this->get_IsDieing = (bool (*)(void *))getRealOffset(oxo("0x105418A3C"));    
    this->get_MaxHP = (int (*)(void *))getRealOffset(oxo("0x1054A4DB4"));     
    this->GetForward = (Vector3(*)(void *))getRealOffset(oxo("0x10929C128"));  
    this->set_aim = (void (*)(void *, Quaternion))getRealOffset(oxo("0x105433004"));   
    this->get_IsSighting = (bool (*)(void *))getRealOffset(oxo("0x1054AC1F4"));  
    this->get_IsFiring = (bool (*)(void *))getRealOffset(oxo("0x10541B560"));   
    this->name = (monoString * (*)(void *player)) getRealOffset(oxo("0x10542D3A4"));   
    
    this->_GetHeadPositions = (void *(*)(void *))getRealOffset(oxo("0x1054C43D4")); 
    this->_newHipMods = (void *(*)(void *))getRealOffset(oxo("0x1054C4584"));
    this->_GetLeftAnkleTF = (void *(*)(void *))getRealOffset(oxo("0x1054C49D4"));
    this->_GetRightAnkleTF = (void *(*)(void *))getRealOffset(oxo("0x1054C4AE0"));
    this->_GetLeftToeTF = (void *(*)(void *))getRealOffset(oxo("0x1054C4BEC"));
    this->_GetRightToeTF = (void *(*)(void *))getRealOffset(oxo("0x1054C4CF8"));
    this->_getLeftHandTF = (void *(*)(void *))getRealOffset(oxo("0x1054320D8"));
    this->_getRightHandTF = (void *(*)(void *))getRealOffset(oxo("0x1054321DC"));
    this->_getLeftForeArmTF = (void *(*)(void *))getRealOffset(oxo("0x1054322E0"));
    this->_getRightForeArmTF = (void *(*)(void *))getRealOffset(oxo("0x1054323E4"));
}

namespace Camera$$WorldToScreen {
    ImVec2 Regular(Vector3 pos) {
        auto cam = game_sdk->get_camera();
        if (!cam) return {0, 0};
        Vector3 worldPoint = game_sdk->WorldToScreenPoint(cam, pos);
        Vector3 location;
        int ScreenWidth = ImGui::GetIO().DisplaySize.x;
        int ScreenHeight = ImGui::GetIO().DisplaySize.y;
        location.x = ScreenWidth * worldPoint.x;
        location.y = ScreenHeight - worldPoint.y * ScreenHeight;
        location.z = worldPoint.z;
        return {location.x, location.y};
    }

    ImVec2 Checker(Vector3 pos, bool &checker) {
        auto cam = game_sdk->get_camera();
        if (!cam) return {0, 0};
        Vector3 worldPoint = game_sdk->WorldToScreenPoint(cam, pos);
        Vector3 location;
        int ScreenWidth = ImGui::GetIO().DisplaySize.x;
        int ScreenHeight = ImGui::GetIO().DisplaySize.y;
        location.x = ScreenWidth * worldPoint.x;
        location.y = ScreenHeight - worldPoint.y * ScreenHeight;
        location.z = worldPoint.z;
        checker = location.z > 1;
        return {location.x, location.y};
    }
}

Vector3 GetBonePosition(void *player, void *(*transformGetter)(void *)) {
    if (!player || !transformGetter) return Vector3();
    void *transform = transformGetter(player);
    return transform ? game_sdk->get_position(game_sdk->Component_GetTransform(transform)) : Vector3();
}

Vector3 GetHitboxPosition(void* player, int hitbox) {
    if (!player) return Vector3::zero();
    switch (hitbox) {
        case 0: return GetBonePosition(player, game_sdk->_GetHeadPositions);
        case 1: {
            Vector3 headPos = GetBonePosition(player, game_sdk->_GetHeadPositions);
            return headPos == Vector3::zero() ? headPos : Vector3(headPos.x, headPos.y - 0.05f, headPos.z);
        }
        case 2: {
            Vector3 headPos = GetBonePosition(player, game_sdk->_GetHeadPositions);
            return headPos == Vector3::zero() ? headPos : Vector3(headPos.x, headPos.y - 0.2f, headPos.z);
        }
        default: return GetBonePosition(player, game_sdk->_GetHeadPositions);
    }
}

Vector3 getPosition(void *player) {
    return game_sdk->get_position(game_sdk->Component_GetTransform(player));
}
```
