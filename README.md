# HomeBackRing

[![Platform](https://img.shields.io/badge/platform-iOS%2015%2B-blue)](https://github.com/3449919932/HomeBackRing)
[![License](https://img.shields.io/badge/license-MIT-green)](LICENSE)
[![Version](https://img.shields.io/badge/version-4.0.23.25-orange)](RELEASE-4.0.23.md)

> 当前定稿：4.0.23.25。见 [RELEASE-4.0.23.md](RELEASE-4.0.23.md)。

**碰一下 Home 键的金属环（或机械 Home 键短按），就返回上一级**，不需要点屏幕上的返回按钮。正常按压回主页、双击多任务、长按 Siri / Reachability 全部保持系统原生。

支持**固态压感 Home 键**（iPhone 7/8/SE2/SE3 的碰环）和**机械 Home 键**（iPad、iPhone 6s 及更早的短按），自动识别设备类型，也可以在设置里手动指定。

## 安装

1. 到 Releases 下载对应包：
   - **rootHide**：`*_iphoneos-arm64e.deb`
   - **rootless**（Dopamine 等）：`*_iphoneos-arm64.deb`
2. 用 Sileo / Filza 安装，**respring** 生效。
3. 卸载：`dpkg -r com.dafeiyu.homebackring`

## 怎么用

| 设备类型 | 触发方式 | 效果 |
|---|---|---|
| 固态压感 Home（iPhone 7/8/SE2/SE3） | 手指完整覆盖金属环 + 中心，松手 | 返回上一级 |
| 机械 Home（iPad、iPhone 6s 及更早） | 短按（< 0.35s） | 返回上一级 |
| 机械 Home | 长按（≥ 0.35s） | 回主页（拦掉 Siri） |
| 机械 Home 锁屏时 | 短按 | 进主页 |

- 键盘弹出时：先收键盘，不会直接退页面。
- 正常按压 / 双击 / 长按 / 指纹支付：系统原生行为，不误触发返回。
- 返回动作走 App 侧完整返回链：收键盘 → 关模态/看图浮层 → 点返回控件 → 导航栈 pop。
- **Home 键识别模式**：默认自动识别；识别错了到「设置 → 快速设置 → 返回行为 → Home 键识别」强制指定（自动 / 机械按压 / 碰环轻触），改完需 respring。

## 设置页

「设置 → HomeBackRing」，修改即时热加载，无需重启 SpringBoard（仅切换识别模式需 respring）。

- **快速设置**：总开关、原生优先、未知 App 安全模式、返回模式、Home 键识别模式
- **返回行为**：按 App 配置返回策略（跟随全局 / 通用 / 仅原生 / 安全停止 / 禁用）、页面级规则、适配器开关
- **应用管理**：自动发现已安装 App，单独配置；App 适配详情
- **诊断与日志**：诊断模式、功能自检（显示真实机型与 Home 键类型）、碰环/广告记录、分享诊断报告
- **高级**：导入 / 导出配置、恢复默认、重启 SpringBoard

默认行为保持与 3.19 一致：启用、全局通用、未知 App 走通用策略、原生优先关闭。升级后不会因为新增设置而突然失效。

## 适用设备

- ✅ **固态压感 Home 键**：iPhone 7 / 8 / 8 Plus、iPhone SE 2 / SE 3（碰环识别）
- ✅ **机械 Home 键**：iPad 5/6/7/8/9、iPhone 5s/6/6s/SE1（短按识别）
- ❌ **全面屏机型**（iPhone X 及以后）：无 Home 键，不适用

## 系统支持

- iOS 15.0 及以上（`firmware (>= 15.0)`），arm64 + arm64e 双架构
- 实测：iPhone SE3 / iOS 16.1 / rootHide；iPad 机械 Home 键
- iOS 17 / 18：未适配

## 隐根黑名单说明（重要）

RootHide 把某个 App 加入黑名单后，该 App 完全不加载越狱环境的内容，包括本插件的 App 侧 dylib。此时：

- SpringBoard 仍会发返回通知，但黑名单 App 收不到 → **碰环/短按对它无效**；
- 这是隐根的结构性隔离，不是插件 bug，调参与改代码都无法绕过；
- 解决办法只有把该 App 移出隐根黑名单（代价是它可能检测到越狱），或在该 App 内用手势自行返回。

诊断报告里：某个 App 只有 `sb-backreq` 而没有 `back-req`，说明该 App 的 dylib 没加载（filter 未命中或隐根黑名单）。

## 编译

```sh
export THEOS=$HOME/theos
make clean && make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide   # roothide
make clean && make package FINALPACKAGE=1                                 # rootless
```

如果机器没有 `lzma`/`xz`，追加 `THEOS_PLATFORM_DEB_COMPRESSION_TYPE=gzip`。产物在 `packages/`。

## 实现

- **识别层（SpringBoard）**：复刻 DVirtualHome 的手势框架。固态设备创建一个低阈值的 `UILongPressGestureRecognizer` 监听金属环碰触，松手后 0.18s 触发返回；机械设备 hook `SBHomeHardwareButton` 的按下/松开回调，短按触发返回、长按放行回主页。两套按机型自动二选一，避免同一批回调被重复 hook。
- **执行层（App 侧）**：收到 Darwin 通知后按配置闸门执行返回链，内置 0.6s 去抖、指纹/认证期间跳过、敏感浮层保护。
- **设置页**：PreferenceLoader bundle（`HomeBackRingPrefs`），依赖 `preferenceloader`。
- 无网络、不上传数据；默认不写日志文件。

## 已知限制

- 部分 App 的自定义浮层（微信朋友圈看图等）依赖私有手势结构，可能无法关闭或行为不稳定。
- QQ 横屏个人页禁用了系统侧滑返回且使用自研导航栈（不走原生 pop），此时返回失效；竖屏可正常返回。这是 QQ 自身行为，非插件问题。
- Flutter / 自绘导航 App 可能不返回。
- 隐根黑名单内的 App 无法返回（见上一节）。
- 个别反越狱检测 App 可能闪退。

## 卸载

```sh
dpkg -r com.dafeiyu.homebackring
killall -9 SpringBoard
```

## License

MIT
