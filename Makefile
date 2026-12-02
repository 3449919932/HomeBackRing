TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME ?= rootless
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = HomeBackRing
HomeBackRing_FILES = Tweak.xm shared/HBConfig.m
HomeBackRing_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Ishared
HomeBackRing_FRAMEWORKS = UIKit Foundation

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += appside prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
