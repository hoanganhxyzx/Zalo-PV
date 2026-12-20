TARGET := iphone:clang:latest:15.1
ARCHS := arm64
THEOS_PACKAGE_SCHEME ?= rootless
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ZaloPV
ZaloPV_FILES = src/PVLog.m src/PVAudioTap.c src/PVRecorder.m src/PVAutoReply.m src/PVCallUI.m src/PVBook.m src/PVBookUI.m src/PVAntiRecall.m src/PVMedia.m src/Tweak.xm src/fishhook.c
ZaloPV_CFLAGS = -fobjc-arc -Wno-unused-function -Wno-deprecated-declarations
ZaloPV_FRAMEWORKS = UIKit AVFoundation AVKit AudioToolbox CallKit UserNotifications UniformTypeIdentifiers Photos

include $(THEOS_MAKE_PATH)/tweak.mk
