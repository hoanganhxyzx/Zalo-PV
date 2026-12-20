TARGET := iphone:clang:latest:15.0
ARCHS = arm64
THEOS_PACKAGE_SCHEME :=
include $(THEOS)/makefiles/common.mk
LIBRARY_NAME = ZaloPVCompat
ZaloPVCompat_FILES = ZPVCompat.mm Paths.mm PluginsInject.mm SecRebinds.xm GroupDefaultsMirror.xm fishhook/fishhook.c
ZaloPVCompat_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-function -I. -DFBP_NOTIFY_BRIDGE=1
ZaloPVCompat_FRAMEWORKS = Foundation Security MobileCoreServices UserNotifications
ZaloPVCompat_LOGOSFLAGS = -c generator=internal
ZaloPVCompat_LDFLAGS = -Wl,-dead_strip_dylibs
ZaloPVCompat_INSTALL_PATH = /Library/Frameworks
include $(THEOS_MAKE_PATH)/library.mk
