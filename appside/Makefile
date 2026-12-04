TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = HomeBackRingApp
HomeBackRingApp_FILES = Tweak.x
HomeBackRingApp_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
HomeBackRingApp_FRAMEWORKS = UIKit Foundation LocalAuthentication

include $(THEOS_MAKE_PATH)/tweak.mk
