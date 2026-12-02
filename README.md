# HomeBackRing

[![Release](https://img.shields.io/github/v/release/3449919932/HomeBackRing?include_prereleases&label=release)](https://github.com/3449919932/HomeBackRing)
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

## 4.0 设置页

安装后在「设置 → HomeBackRing」中配置，修改即时热加载（Darwin 通知），无需重启 SpringBoard。

- **总开关**：启用插件 / 原生优先 / 未知 App 安全模式
- **全局模式**：3.19 通用（全部 App 生效，默认）/ 仅已配置 App 生效
- **App 适配**：自动发现已安装 App，按 Bundle ID 配置返回策略
  - 模式：跟随全局 / 通用（3.19）/ 仅原生 / 安全停止 / 禁用
  - 适配器开关：模态导航 dismiss、全屏看图 tap、顶部返回按钮（原生返回必开）
  - 页面级规则：按 `pageKey` 子串匹配覆盖模式（如 `WCImageFullScreen`）
  - 黑名单：整个 App 完全不动作
- **诊断**：诊断模式（只观察）、适配器运行状态、分享报告、清空记录
- **配置**：导出 / 导入 plist、恢复默认、重启 SpringBoard

### 默认行为与 3.19 一致

4.0 默认值刻意保持 3.19 行为：启用、全局通用、未知 App 走通用策略、适配器全开、原生优先关闭。
升级后不会因为新增设置而突然失效。想更保守，可打开「未知 App 安全模式」或把全局改为「仅已配置 App 生效」。

## 适用设备（重要）
- ✅ 固态/压感 Home 键：iPhone 7 / 8 / 8 Plus、iPhone SE 2 / SE 3
- ❌ 机械式 Home 键：iPad 全系、iPhone 6s 及更早 —— 没有电容覆盖检测，碰环手势物理上无法识别
- ❌ 全面屏机型：无 Home 键，不适用

## 系统支持
- iOS 15.0 及以上（`firmware (>= 15.0)`）
- 实测：iPhone SE3 / iOS 16.1 / rootHide（roothide）
- iOS 15：理论支持，未实机验证
- iOS 17 / 18：未适配

## 越狱形态 / 编译
```sh
export THEOS=$HOME/theos
make clean && make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide   # roothide
make clean && make package FINALPACKAGE=1                                 # rootless
```

若机器没有 `lzma`/`xz`（Theos 默认压缩），追加 `THEOS_PLATFORM_DEB_COMPRESSION_TYPE=gzip`：

```sh
make package FINALPACKAGE=1 THEOS_PLATFORM_DEB_COMPRESSION_TYPE=gzip
```

产物在 `packages/`：
- `com.dafeiyu.homebackring_4.0_iphoneos-arm64e.deb`（roothide）
- `com.dafeiyu.homebackring_4.0_iphoneos-arm64.deb`（rootless）

## 架构
`ARCHS = arm64 arm64e`，dylib 双架构，Theos 自动合并为 fat binary。

## 实现
- SpringBoard 侧：复刻 DVirtualHome 的手势框架，只创建一个 `UILongPressGestureRecognizer` 监听 Home 键碰环；
  运行时 hook Home 键按压判定，碰环松手后 0.18s 执行返回；0.6s 去抖防止一次退多级；
  指纹认证期间（`_SBTransientOverlayPresentedEntity`）禁用；总开关关闭时不发请求。
- App 侧：收键盘 → 关模态/导航容器 → 看图浮层的“点一下关闭”手势 → 返回类控件 → 导航栈 pop。
  4.0 在入口加配置闸门（全局 / 黑名单 / 模式 / 页面规则），默认路径与 3.19 完全一致。
- 设置页：PreferenceLoader bundle（`HomeBackRingPrefs`），依赖 `preferenceloader`。
- 无网络、不上传数据；默认不写日志文件。

## 3.19 基线（不要回退）
- 系统应用（Bundle ID 以 com.apple. 开头）只做「收键盘 + pop 导航栈」；找不到可返回的栈时不执行任何动作，不会误关回主屏
- 已实测通过：微信/QQ 聊天页、微信朋友圈看图（基本可用）、微信图片、酷安看图、抖音评论、Sileo 逐级返回、设置逐级返回、指纹支付不误触发
- 不要 dismiss 被 present 的主界面；不要用 `singletap`；不要点非顶部区域的“取消/关闭”；不要 detach 控制器

## 已知限制
- 部分 App 的自定义浮层（如微信朋友圈看图）依赖私有手势结构，可能无法关闭或行为不稳定
- Flutter / 自绘导航 App 可能不返回
- 个别反越狱检测 App 可能闪退
- 专用适配器（WeChatPhoto / WeChatChat / Coolapk / DouyinComment）为 4.1 计划，当前设置页只保留开关位，实际仍走 3.19 通用链

## 卸载
```sh
dpkg -r com.dafeiyu.homebackring
find / \( -path '*/DynamicLibraries/HomeBackRing*' -o -path '*/TweakInject/HomeBackRing*' \) -print -delete 2>/dev/null
killall -9 SpringBoard
```

## License
MIT
