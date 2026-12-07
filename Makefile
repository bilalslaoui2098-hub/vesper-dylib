export THEOS ?= $(HOME)/theos

ARCHS = arm64 arm64e

DEBUG = 0
FINALPACKAGE = 1
FOR_RELEASE = 1

THEOS_PACKAGE_SCHEME = rootless
THEOS_LEAN_AND_MEAN = 1
THEOS_NO_DEFAULTS = 1

TARGET = iphone:clang:latest:15.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = vesper

# Optional obfuscation flags
OBFUSCATION_FLAGS = \
	-mllvm -enable-strcry \
	-mllvm -enable-cffobf \
	-mllvm -enable-bcfobf \
	-mllvm -enable-subobf \
	-mllvm -enable-splitobf

# C++ / Objective-C++ compiler flags
$(TWEAK_NAME)_CCFLAGS = \
	-std=c++17 \
	-fno-rtti \
	-DNDEBUG \
	-Wall \
	-Wno-deprecated-declarations \
	-Wno-unused-variable \
	-Wno-unused-value \
	-Wno-unused-function \
	-fvisibility=hidden \
	-x objective-c++

# C / Objective-C compiler flags
$(TWEAK_NAME)_CFLAGS = \
	-fobjc-arc \
	-Wall \
	-Wno-deprecated-declarations \
	-Wno-unused-variable \
	-Wno-unused-value \
	-Wno-unused-function \
	-Wno-error \
	-fvisibility=hidden

# Include directories
$(TWEAK_NAME)_CCFLAGS += \
	-I$(THEOS_PROJECT_DIR)/API \
	-I$(THEOS_PROJECT_DIR)/bypass \
	-I$(THEOS_PROJECT_DIR)/KittyMemory \
	-I$(THEOS_PROJECT_DIR)/IMGUI

# Source files
#
# bypass/bypass.mm is intentionally excluded because it contains
# a standalone main() and dlopen() executable entry point.
$(TWEAK_NAME)_FILES = \
	ImGuiDrawView.mm \
	satooBY.mm \
	$(wildcard Esp/*.mm) \
	$(wildcard Esp/*.m) \
	$(wildcard IMGUI/*.cpp) \
	$(wildcard IMGUI/*.mm) \
	$(wildcard FF.mm) \
	$(wildcard Hook/*.c) \
	$(wildcard KittyMemory/*.cpp) \
	$(wildcard KittyMemory/*.mm) \
	$(wildcard Soooto/*.m) \
	bypass/BPEngineHardened.mm \
	bypass/BPPACBypass.mm \
	bypass/BPBypassCoordinator.mm \
	bypass/fishhook.c \
	bypass/BPSpoofHardened.mm

# Frameworks
$(TWEAK_NAME)_FRAMEWORKS = \
	UIKit \
	Foundation \
	Security \
	QuartzCore \
	CoreGraphics \
	CoreText \
	AVFoundation \
	Accelerate \
	GLKit \
	SystemConfiguration \
	GameController \
	AdSupport \
	SafariServices \
	AudioToolbox

# Static libraries
$(TWEAK_NAME)_LDFLAGS += \
	$(THEOS_PROJECT_DIR)/API/libAPIClient.a \
	$(THEOS_PROJECT_DIR)/SatooScan/SATOO

# arm64e PAC / branch-protection flags
$(TWEAK_NAME)_arm64e_CCFLAGS += \
	-mbranch-protection=standard \
	-msign-return-address=all \
	-mpacbti

# Keep warnings from third-party code from failing the release build
$(TWEAK_NAME)_CCFLAGS += \
	-Wno-unused-parameter \
	-Wno-unused-private-field \
	-Wno-deprecated-declarations

include $(THEOS)/makefiles/tweak.mk
