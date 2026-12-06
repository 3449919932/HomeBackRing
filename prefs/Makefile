TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = HomeBackRingPrefs
HomeBackRingPrefs_FILES = HBRootListController.m \
                          HBSettingsGroupController.m \
                          HBUIHelper.m \
                          HBAppListController.m \
                          HBSpecialAppsController.m \
                          HBAppDetailController.m \
                          HBPageRulesController.m \
                          HBAdapterStatusController.m \
                          HBSelfCheckController.m \
                          HBAdSkipController.m \
                          HBImportExportController.m \
                          HBHelpController.m \
                          HBAppScanner.m \
                          HBChoiceController.m \
                          ../shared/HBConfig.m \
                          ../shared/HBDeviceInfo.m
HomeBackRingPrefs_INSTALL_PATH = /Library/PreferenceBundles
# Preferences 是私有框架，Xcode 自带 SDK 里没有；仓库内 vendored .tbd 提供链接信息。
# 必须正常链接 Preferences（two-level bind），不要再用 dynamic_lookup 产生 flat-namespace 绑定。
HomeBackRingPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -I../shared
HomeBackRingPrefs_FRAMEWORKS = UIKit Foundation Preferences
HomeBackRingPrefs_LDFLAGS = -F$(THEOS_PROJECT_DIR)/vendor/Preferences

include $(THEOS_MAKE_PATH)/bundle.mk
