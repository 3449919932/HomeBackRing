# HomeBackRing 4.0 / 4.0.1 — M1/M2 Release 说明

发布日期：2026-12-02
基线：3.19（稳定返回逻辑未改动）

## 4.0.1 热修复（当前交付）

- 修复：设置入口能显示，但点进去报 `未能载入软件包 “HomeBackRingPrefs.bundle”` / `bad bind opcode 0x00`
- 根因：prefs bundle 之前用 `-fno-autolink` + `-undefined dynamic_lookup` 链接，Preferences 符号是 flat-namespace 绑定；iOS 16 dyld 解析失败
- 修复：改为正常链接 `Preferences.framework`，仓库内 vendored `Preferences.tbd` 提供 `PSListController._specifiers`、`PSSpecifier.action` 等私有 ivar 符号；包内 flat-namespace 绑定数为 0
- 版本：`4.0.1`；只动 prefs bundle 链接方式，未改 3.19 返回链
- 根控制器类名改为 `HB4RootListController`，避免与 CepheiPrefs 等插件的同名类冲突
- 安装：覆盖安装后 respring

## 包

| 包 | 用途 |
|---|---|
| `com.dafeiyu.homebackring_4.0.1_iphoneos-arm64e.deb` | rootHide（roothide） |
| `com.dafeiyu.homebackring_4.0.1_iphoneos-arm64.deb` | rootless（Dopamine 等） |

安装后 respring 一次；设置入口为「设置 → HomeBackRing」。

> 如果入口不显示但碰环仍有效，先确认已安装 roothide 版 `preferenceloader`；另外设置页的 `HomeBackRing.plist`、`HomeBackRingPrefs.bundle/Info.plist`、`Root.plist` 必须是 644 权限（本包已强制修正，旧包为 600 时 Settings 以 mobile 用户读不到，入口会直接消失）。
>
> 如果入口已显示、点进去报 `未能载入软件包 “HomeBackRingPrefs.bundle”` / `bad bind opcode 0x00`，说明装的是旧构建：旧 bundle 用 `-undefined dynamic_lookup` 产生 flat-namespace 绑定。本版已改为正常链接 `Preferences`（two-level bind），重装本包并 respring 即可。

## 新增

- 设置页：总开关 / 原生优先 / 未知 App 安全模式 / 全局模式
- 按 App 配置：自动发现已安装 App，支持搜索、图标、系统 App 显示
- 每 App：返回模式（跟随全局 / 通用 / 仅原生 / 安全停止 / 禁用）、适配器开关、页面级规则、黑名单
- 页面级规则：`pageKey` 子串匹配，支持增删改
- 诊断：只观察模式、最近 30 次碰环事件、分享报告、清空
- 配置：导出/导入 plist、恢复默认、重启 SpringBoard
- 配置热加载：Darwin 通知，改完即生效，无需重装/respring

## 默认行为

**与 3.19 完全一致**：启用、全局通用、未知 App 通用、适配器全开、原生优先关闭。
新增设置只做“减法/覆盖”，不会让老用户升级后突然失效。

想更保守可打开「未知 App 安全模式」或把全局模式改为「仅已配置 App 生效」。

## 兼容 / 限制

- 设备：iPhone 7 / 8 / 8 Plus、iPhone SE 2 / SE 3（固态/压感 Home 键）
- 系统：iOS 15.0+（实测 iPhone SE3 / iOS 16.1 / rootHide）
- 机械 Home 键（iPad、iPhone 6s 及更早）与全面屏机型不可用
- 专用适配器（WeChatPhoto / WeChatChat / Coolapk / DouyinComment）为 4.1 计划，当前仅保留开关位，实际仍走 3.19 通用链
- 依赖 `preferenceloader`（设置页入口）

## 已知问题

- 部分 App 自定义浮层（微信朋友圈看图）依赖私有手势结构，可能不稳定
- Flutter / 自绘导航 App 可能不返回
- 个别反越狱检测 App 可能闪退

## 升级 / 回滚

- 直接覆盖安装 4.0 即可沿用现有行为；无需迁移配置（默认无配置）
- 回滚：安装 3.19 包，或 `dpkg -r com.dafeiyu.homebackring` 后重装 3.19

## 验证状态

- 编译、plist 校验、配置逻辑单元测试已通过（详见 `TEST-4.0-M1M2.md`）
- 13 项实机验收待 iPhone SE3 环境执行
