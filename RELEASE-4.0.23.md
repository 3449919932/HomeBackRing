# HomeBackRing 发布说明

## 4.5.2（当前定稿）

- **酷安连跳修复**：详情页优先从可见 VC 找到正确的导航栈 pop 一级，不再点 App 自带返回控件直接跳回主列表；分栏容器优先取 detail 列，parent 链找不到可 pop 栈时全局 DFS 兜底。
- 保留 0.6s 防抖，SpringBoard 侧判定逻辑未改动。

## 4.5.1

- **定向通知**：返回请求通知名带上前台 App 的 Bundle ID，辅助触控/输入法等被全局注入的进程不再抢答返回。
- **窗口自检**：只有真实前台 App 主窗口才执行返回链。

## 4.5

在 4.1 全平台适配闭环基础上，完成 iPad 横竖屏逐层返回与特殊适配 App 的收尾，真机验证通过。

### 主要更新（相对 4.0.23.25）
- **特殊适配 App 小黑屋**：设置内有真实开关，按 App 单独启用/关闭；关闭后只走原生返回链。
- **小红书**：看图、视频、笔记评论逐层返回，修复看图跳两级、视频不能返回；开关真实生效。
- **抖音**：评论区与图片浏览器均能正常关闭，借用左上角关闭按钮 + 浮层适配，避免重复打开变白。
- **QQ**：聊天页键盘两步返回（先收键盘、再返回）；iPad 横屏/竖屏群聊详情、群文件、空间动态、设置等逐级返回，不跳主页；手机端原链路保持不变。
- **广告跳过**：新增「获取跳过广告更新」，从 GitHub raw 拉取 `AdRules.json`。
- **返回震动档位**、设置页体验与版本号同步更新。

### 已知限制
- 隐根黑名单内的 App 因结构性隔离无法返回（详见 README）。
- Flutter / 完全自绘导航的 App 可能不返回。
- 个别反越狱检测 App 可能闪退。

### 交付物
- `com.dafeiyu.homebackring_4.5_iphoneos-arm64.deb`（rootless）
- `com.dafeiyu.homebackring_4.5_iphoneos-arm64e.deb`（rootHide）

## 4.0.23.25（历史定稿）

连按闪退根治、机械/碰环双模式、诊断报告、打赏入口、新设置图标；当时已知 iPad 横屏抖音评论、小红书看图跳两级未解决（已在 4.5 修复）。

## 4.0.23.2（历史）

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
