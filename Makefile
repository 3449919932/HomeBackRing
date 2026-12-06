TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME ?= rootless
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = HomeBackRing
HomeBackRing_FILES = Tweak.xm HBMechanicalHome.m shared/HBConfig.m shared/HBDeviceInfo.m
HomeBackRing_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Ishared
HomeBackRing_FRAMEWORKS = UIKit Foundation IOKit

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += appside prefs
include $(THEOS_MAKE_PATH)/aggregate.mk

# Settings.app runs as mobile; preference plists must stay world-readable.
before-package::
	@chmod -R a+rX "$(THEOS_STAGING_DIR)/Library/PreferenceBundles" 2>/dev/null || true
	@find "$(THEOS_STAGING_DIR)/Library/PreferenceLoader" -type f -exec chmod 644 {} + 2>/dev/null || true
