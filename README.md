# HomeBackRing

[![Release](https://img.shields.io/github/v/release/3449919932/HomeBackRing?include_prereleases&label=release)](https://github.com/3449919932/HomeBackRing/releases)
[![Platform](https://img.shields.io/badge/platform-iOS%2015%2B-blue)](https://github.com/3449919932/HomeBackRing)
[![License](https://img.shields.io/badge/license-MIT-green)](LICENSE)

覆盖 Home 键（金属环 + 中心）后松手 = 返回上一级；按压回主页、双击多任务、长按等保持系统原生。

## 安装

1. 到 [Releases](https://github.com/3449919932/HomeBackRing/releases) 下载对应包：
   - rootHide（roothide）：`*_iphoneos-arm64e.deb`
   - rootless（Dopamine 等）：`*_iphoneos-arm64.deb`
2. 用 Sileo / Filza 安装，respring 生效。
3. 卸载：`dpkg -r com.dafeiyu.homebackring`。

> iPad 等机械 Home 键设备不可用（没有电容覆盖检测）；iOS 15 理论支持，实测环境为 iPhone SE3 / iOS 16.1。

## 功能
- 手指完整覆盖 Home 键（金属环 + 中心）后松手 → 返回上一级
- 键盘弹出时 → 先收起键盘
- 正常按压 / 双击 / 长按 / 指纹支付 → 保持系统原生行为，不会误触发返回

## 适用设备（重要）
- ✅ 固态/压感 Home 键：iPhone 7 / 8 / 8 Plus、iPhone SE 2 / SE 3
- ❌ 机械式 Home 键：iPad 全系、iPhone 6s 及更早 —— 没有电容覆盖检测，碰环手势物理上无法识别
- ❌ 全面屏机型：无 Home 键，不适用

## 系统支持
- iOS 15.0 及以上（`firmware (>= 15.0)`）
- 实测：iPhone SE3 / iOS 16.1 / rootHide（roothide）
- iOS 15：理论支持，未实机验证
- iOS 17 / 18：未适配

## 越狱形态
- rootless（Dopamine 等）：`make package FINALPACKAGE=1`
- roothide：`make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide`

## 架构
`ARCHS = arm64 arm64e`，dylib 双架构，Theos 自动合并为 fat binary。

## 编译
```sh
export THEOS=$HOME/theos
make clean && make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide   # roothide 包
make clean && make package FINALPACKAGE=1                                 # rootless 包
```

产物在 `packages/`：
- `com.dafeiyu.homebackring_3.19_iphoneos-arm64e.deb`（roothide）
- `com.dafeiyu.homebackring_3.19_iphoneos-arm64.deb`（rootless）

## 实现
- SpringBoard 侧：复刻 DVirtualHome 的手势框架，只创建一个 `UILongPressGestureRecognizer` 监听 Home 键碰环；
  运行时 hook Home 键按压判定，碰环松手后 0.18s 执行返回；0.6s 去抖防止一次退多级；
  指纹认证期间（`_SBTransientOverlayPresentedEntity`）禁用。
- App 侧：收键盘 → 关模态/导航容器 → 看图浮层的“点一下关闭”手势 → 返回类控件 → 导航栈 pop。
- 无日志、无网络、不上传数据。

## 3.19 说明
- 系统应用（Bundle ID 以 com.apple. 开头）只做「收键盘 + pop 导航栈」；找不到可返回的栈时不执行任何动作，不会误关回主屏
- 已实测通过：微信/QQ 聊天页、微信朋友圈看图（基本可用）、微信图片、酷安看图、抖音评论、Sileo 逐级返回、设置逐级返回、指纹支付不误触发
- 代码内不再写任何日志文件

## 已知限制
- 部分 App 的自定义浮层（如微信朋友圈看图）依赖私有手势结构，可能无法关闭或行为不稳定
- Flutter / 自绘导航 App 可能不返回
- 个别反越狱检测 App 可能闪退

## 卸载
```sh
dpkg -r com.dafeiyu.homebackring
find / \( -path '*/DynamicLibraries/HomeBackRing*' -o -path '*/TweakInject/HomeBackRing*' \) -print -delete 2>/dev/null
killall -9 SpringBoard
```

## License
MIT
