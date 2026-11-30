TARGET := iphone:clang:latest:15.0
ARCHS = arm64
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = modelspooferprefs
modelspooferprefs_FILES = RootListController.m
modelspooferprefs_FRAMEWORKS = UIKit
modelspooferprefs_PRIVATE_FRAMEWORKS = Preferences
modelspooferprefs_INSTALL_PATH = /Library/PreferenceBundles
modelspooferprefs_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/bundle.mk
