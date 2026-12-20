TARGET := iphone:clang:latest:15.1
ARCHS := arm64
THEOS_PACKAGE_SCHEME ?= rootless
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = PVCallRecorder
PVCallRecorder_FILES = src/PVAudioTap.c src/PVRecorder.m src/PVCallUI.m src/Tweak.xm src/fishhook.c
PVCallRecorder_CFLAGS = -fobjc-arc -Wno-unused-function -Wno-deprecated-declarations
PVCallRecorder_FRAMEWORKS = UIKit AVFoundation AVKit AudioToolbox CallKit

include $(THEOS_MAKE_PATH)/tweak.mk
