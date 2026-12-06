export THEOS ?= $(HOME)/theos
export CC = ccache gcc
export CXX = ccache g++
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

OBFUSCATION_FLAGS = -mllvm -enable-strcry -mllvm -enable-cffobf -mllvm -enable-bcfobf -mllvm -enable-subobf -mllvm -enable-splitobf

$(TWEAK_NAME)_CCFLAGS = -std=c++17 -fno-rtti -DNDEBUG -Wall -Wno-deprecated-declarations -Wno-unused-variable -Wno-unused-value -Wno-unused-function -fvisibility=hidden
$(TWEAK_NAME)_CCFLAGS += -x objective-c++

$(TWEAK_NAME)_CFLAGS = -fobjc-arc -Wall -Wno-deprecated-declarations -Wno-unused-variable -Wno-unused-value -Wno-unused-function -fvisibility=hidden -fobjc-arc -Wno-error

$(TWEAK_NAME)_FRAMEWORKS = UIKit Foundation Security QuartzCore CoreGraphics CoreText AVFoundation Accelerate GLKit SystemConfiguration GameController AdSupport

$(TWEAK_NAME)_FILES = ImGuiDrawView.mm satooBY.mm \
	$(wildcard Esp/*.mm) $(wildcard Esp/*.m) \
	$(wildcard IMGUI/*.cpp) $(wildcard IMGUI/*.mm) \
	$(wildcard FF.mm) \
	$(wildcard Hook/*.c) \
	$(wildcard KittyMemory/*.cpp) $(wildcard KittyMemory/*.mm) \
	$(wildcard Soooto/*.m) \
	$(wildcard API/APIClient.h) $(wildcard API/libAPIClient.a) \
	bypass/bypass.m \
	bypass/BPEngineHardened.m \
	bypass/BPPACBypass.m \
	bypass/BPBypassCoordinator.m \
	bypass/fishhook.c \
	bypass/BPSpoofHardened.m

$(TWEAK_NAME)_FRAMEWORKS += UIKit Foundation SystemConfiguration SafariServices AudioToolbox Accelerate

$(TWEAK_NAME)_LDFLAGS += SatooScan/SATOO

# PAC support for arm64e
ifeq ($(findstring arm64e,$(ARCHS)),arm64e)
	$(TWEAK_NAME)_CCFLAGS += -mbranch-protection=standard -msign-return-address=all -mpacbti
endif

include $(THEOS)/makefiles/tweak.mk