TARGET := iphone:clang:latest:15.0
ARCHS = arm64
THEOS_PACKAGE_SCHEME = rootless

INSTALL_TARGET_PROCESSES = SpringBoard Preferences

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ProMaxUI

ProMaxUI_FILES = Tweak.xm
ProMaxUI_FRAMEWORKS = UIKit Foundation CoreFoundation
ProMaxUI_CFLAGS = -fobjc-arc

SUBPROJECTS += modelspooferprefs

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/aggregate.mk
