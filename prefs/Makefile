TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = HomeBackRingPrefs
HomeBackRingPrefs_FILES = HBRootListController.m \
                          HBAppListController.m \
                          HBAppDetailController.m \
                          HBPageRulesController.m \
                          HBBlacklistController.m \
                          HBAdapterStatusController.m \
                          HBImportExportController.m \
                          HBAppScanner.m \
                          ../shared/HBConfig.m
HomeBackRingPrefs_INSTALL_PATH = /Library/PreferenceBundles
# Preferences 是私有框架，Xcode 自带 SDK 里没有；运行时由“设置”进程提供符号。
# 关闭 clang modules 的自动链接，再用 dynamic_lookup 让链接通过（本机与 CI 都不再依赖私有 SDK）。
HomeBackRingPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -I../shared -fno-autolink
HomeBackRingPrefs_FRAMEWORKS = UIKit Foundation
HomeBackRingPrefs_LDFLAGS = -undefined dynamic_lookup

include $(THEOS_MAKE_PATH)/bundle.mk
