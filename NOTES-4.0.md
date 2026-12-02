# HomeBackRing 4.0 — M1 + M2 交接说明

> 本文对应「设置页 + 配置框架」这一批改动（M1/M2）。
> 基线：3.19（`HomeBackRing-3.19-ARCHIVE.zip` / tag）。适配器 M3、完整诊断 M4 尚未接入。

## 本批做了什么

### M1 配置与 Profile 框架（shared/HBConfig.h/.m）
- 配置域：`com.dafeiyu.homebackring`（`/var/mobile/Library/Preferences/com.dafeiyu.homebackring.plist`）
- 键：`Enabled`、`GlobalMode`、`PreferNative`、`UnknownPolicy`、`Diagnostics`、`Apps`、`Blacklist`
- `Apps[bundleId] = { Enabled, Mode, Adapters[], PageRules[{Match, Mode}] }`
- 页面识别：`pageKey = 顶层控制器 | 导航容器 | presented | keyWindow` 类名拼接，规则大小写不敏感子串匹配
- 热更新：写入后发 Darwin `com.dafeiyu.homebackring.settingschanged`；SpringBoard / App 侧 `HBConfig` 收到后重载
- 未知 App：默认 `generic`（等价 3.19）。可选 `safeStop`（设置页“未知 App 安全模式”），打开后未配置 App 完全不动作
- 单次请求只消费一次：沿用 3.19 的 0.6s 去抖；配置闸门只做前置判定，不新增并发路径

### M2 设置页（prefs/）
- PreferenceLoader bundle：`HomeBackRingPrefs`，入口 `/Library/PreferenceLoader/Preferences/HomeBackRing.plist`
- 页面：
  - `HB4RootListController`：总开关、全局模式、应用入口、诊断、导入导出、恢复默认、重启 SpringBoard
  - `HBAppListController`：LSApplicationWorkspace 自动发现已安装 App，搜索、系统 App 显示开关、图标
  - `HBAppDetailController`：每 App 模式、适配器开关、页面规则入口、黑名单、重置
  - `HBPageRulesController`：新增/编辑/左滑删除页面规则
  - `HBBlacklistController`：黑名单增删
  - `HBAdapterStatusController`：最近碰环事件（时间 / App / pageKey / 模式 / 落点）
  - `HBImportExportController`：导出配置 plist、导出诊断 txt、从文件导入、从默认路径导入
- 需要重启的项：仅“重启 SpringBoard”按钮；其他配置通过 Darwin 通知即时生效

### 诊断（M2 部分，M4 完整 dump 未做）
- 开关默认关；关闭时不写任何记录
- 开启后 App 侧记录 `b / pg / m / r` 四个字段到独立域 `com.dafeiyu.homebackring.diag`（`Events` 最近 30 条、`Log` 最近 200 行）
- 选择 cfprefsd 共享域而不是 App Documents：沙盒 App 之间、设置页与 App 之间都能读；不用磁盘日志文件
- 设置页可查看、清空、导出报告

## 刻意没有照抄清单的地方

1. **未知 App 默认不是 safeStop**。任务清单写“未知 App 默认策略：safeStop”，但这会改变 3.19 对所有未配置 App 的行为，违背“不要破坏 3.19 行为”。
   实现为：默认 `generic`（3.19），提供“未知 App 安全模式”开关；验收项 12 在开关打开后满足。
2. **诊断不进 App Documents**。改用共享 cfprefs 域，便于设置页直接分享；文档已注明。
3. **适配器只落了通用三个 + 原生**。WeChatPhoto / WeChatChat / Coolapk / DouyinComment 在设置页显示为“4.1 适配器（未启用）”，不改变现有行为。

## 3.19 行为保护

- App 侧 `HBPerformGeneric` 是 3.19 `HBHandle` 的逐行搬迁，顺序未变：
  模态导航 dismiss → 系统 App 仅 pop → 看图 tap → presented dismiss → fallback direct → 顶部返回 → 晚到的 presented dismiss → pop → close selector
- 三个启发式步骤（modal / imageTap / topBarBack）默认全开；关掉才改变路径
- 原生返回（pop）永不被关闭
- SpringBoard 侧只加了两处 `enabled` 判断；手势创建、按压仲裁、生识别保护全部未动
- 3.19 的“五不要”仍生效：不 dismiss 主界面、不用 singletap、不点非顶部取消/关闭、不 detach 控制器、系统 App 只键盘+pop

## 构建

```sh
export THEOS=$HOME/theos
make clean && make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide THEOS_PLATFORM_DEB_COMPRESSION_TYPE=gzip
make clean && make package FINALPACKAGE=1 THEOS_PLATFORM_DEB_COMPRESSION_TYPE=gzip
```

- 设置 bundle **正常链接** `Preferences` 私有框架：仓库内 `vendor/Preferences/Preferences.framework/Preferences.tbd` 提供链接存根（含 `PSListController._specifiers`、`PSSpecifier.action` 两个 ivar）。不要再改回 `-fno-autolink` + `-undefined dynamic_lookup`，否则会产生 flat-namespace 绑定，iOS 16 dyld 报 `bad bind opcode 0x00`
- 若机器有 `xz/lzma`，可去掉 `THEOS_PLATFORM_DEB_COMPRESSION_TYPE=gzip`

## 已做验证
- Theos 编译：arm64 + arm64e（两份 dylib、prefs bundle 均为 fat）
- `plutil -lint`：Root.plist / Info.plist / PreferenceLoader 入口全部通过
- HBConfig 逻辑单元测试（macOS Foundation 环境）：默认值、未知策略、Profile、页面规则、适配器开关、黑名单、仅已配置模式、resetAll，全部通过
- deb 内容检查：rootless（`/var/jb/...`）与 roothide（顶层 `Library/...`）路径正确，含 prefs bundle 与 PreferenceLoader 入口
- 权限检查：PreferenceLoader 入口、bundle `Info.plist`、`Root.plist` 均为 644；`HomeBackRingPrefs` 为 755。Settings 以 mobile 用户运行，600 的 plist 会导致入口不显示（已用 Makefile `before-package` 强制 `a+rX`，防止本机 umask 再次产出 600 文件）
- 动态绑定检查：两个包内的 `HomeBackRingPrefs` 都链接 `/System/Library/PrivateFrameworks/Preferences.framework/Preferences`，`dyld_info -fixups` 中 flat-namespace 绑定数为 0；全部 Preferences 符号为 two-level（`Preferences/_OBJC_CLASS_$_PSListController` 等）

## 未做 / 待实机
- M3 适配器（WeChatPhoto / WeChatChat / Coolapk / DouyinComment）
- M4 完整窗口/控制器链 dump、失败快照 5 份
- 实机验收 13 项（需要 iPhone SE3 / iOS 16.1 / rootHide）
