TARGET := iphone:clang:latest:15.0
ARCHS = arm64
THEOS_PACKAGE_SCHEME = rootless

INSTALL_TARGET_PROCESSES = SpringBoard Preferences

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ModelSpoofer

ModelSpoofer_FILES = Tweak.xm
ModelSpoofer_FRAMEWORKS = UIKit Foundation CoreFoundation
ModelSpoofer_CFLAGS = -fobjc-arc

SUBPROJECTS += modelspooferprefs

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/aggregate.mk
