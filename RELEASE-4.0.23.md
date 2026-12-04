# HomeBackRing 4.0.23 发布说明

## 4.0.23.25（定稿）

当前定稿版本。包含机械/碰环双模式、返回链、诊断报告、设置页等全部功能。

主要修复（相对 4.0.23.2）：
- **连按闪退根治**：App 侧返回链回退到 3.19 的直接 pop（去掉延迟重试/强制退栈叠加），连按不再闪退。
- **灵敏度**：防抖恢复 0.6s，连按响应正常。
- **固态端抖音**：filter 补抖音 Bundle ID，碰环返回正常。
- **禁用策略**：补配置同步，说明「仅对被管理 App 生效」。
- **诊断报告**：新增设备信息（机型 / Home 键类型 / iOS 版本 / 越狱环境）。
- **打赏入口**：主页底部微信收款码。
- **设置页图标**：新图标。

已知限制：
- iPad 横屏抖音评论面板、小红书看图返回跳两级问题未解决，暂不纳入本版。

## 4.0.23.2（当前）

本次把机械式 Home 键方案融合进 4.0，并修复相关问题。

### 融合机械 Home 键
- 源自 HomeBackRing 1.0（iPad 6 真机验证）的机械按压识别：短按（< 0.35s）返回上一级、长按（≥ 0.35s）回主页（拦 Siri）、按住 > 1.5s 超时强制回主页、0.6s 防抖、一次按压只判一次。
- 两套方案**二选一启用**：机械模式不安装碰环振动识别器、碰环模式不装机械 hook，避免同一批 Home 回调被重复 hook 互相覆盖。
- 返回执行统一走 4.0 的 App 侧完整返回链；两套方案的通知名统一为 `com.dafeiyu.homeback.backreq`。
- 设置 → 快速设置 → 返回行为 新增「Home 键识别」三选一：自动识别 / 强制机械按压 / 强制碰环轻触。切换后需 respring。

### 修复
- **自动识别统一判定**：Tweak 侧与功能自检页原本分别用 `hw.model` / `hw.machine` 两套判定导致不一致（自检显示固态但自动识别走机械）。新增共享 `HBDeviceInfo`，两侧统一按机型白名单判断。
- **机械锁屏短按进主页**：锁屏时短按不再触发返回，改为放行原生回主页。
- **QQ（com.tencent.mqq）不返回**：App 侧 filter 补上 `com.tencent.mqq` / `com.tencent.qqlite` / `com.tencent.qqhd`，并恢复 `app-loaded` 诊断事件，用于区分「filter 未命中」和「隐根黑名单拦截」。
- **高级页重启 SpringBoard 失效**：改为先发 `com.dafeiyu.homebackring.respring` Darwin 通知再 killall，与首页一致。

### 移除的实验功能
4.0.22.12~22.21 的「无注入应用手势兜底」（IOHIDEvent 合成滑动、AXRuntime 跨进程读取、回执令牌）已全部移除。报告证明隐根黑名单下的 App 进程与界面对 SpringBoard 不可见，纯系统侧触发返回无解；且 system-wide AX hit-test 会卡死 SpringBoard。

## 图标
重画了设置图标：绿色渐变圆环 + 返回箭头，圆角徽章风格，含 29/58/87 三档分辨率。

## 交付物
- `com.dafeiyu.homebackring_4.0.23.2_iphoneos-arm64e.deb`（rootHide）
- `com.dafeiyu.homebackring_4.0.23.2_iphoneos-arm64.deb`（rootless）
