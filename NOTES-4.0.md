# HomeBackRing 4.0 — M1 + M2 交接说明

> 4.0.23.25 变更（禁用选项说明）：用户要求在返回策略「禁用」下标注「仅对被管理的 App 生效」。HBChoiceController cell 改 UITableViewCellStyleSubtitle，indexPath.row==4 时 detailTextLabel 显示说明。另核实返回链顺序（回应用户提问）：配置闸门(禁用/安全停止) → 原生优先pop(若开启) → 键盘收起 → 广告跳过 → [抖音专属:图片→X→评论面板] → 模态导航dismiss → 系统App pop → 通用图片tap → presented dismiss → fallback → 顶部返回按钮 → pop → close selectors。用户以为「先图片再键盘」不准确：键盘在图片之前（除原生优先情况）。
>
> 4.0.23.24 变更（打赏改微信收款码 + filter 收敛）：用户改主意打赏用微信收款码。把用户提供的收款码图（QQ 接收的 jpg 伪装 png）转真 PNG 存 prefs/Resources/DonateQR.png；hb_showDonate 改为模态 PageSheet 显示收款码大图 + 提示「微信扫码打赏」，Done 关闭。另用户担心平板 QQ/抖音 filter 影响其他 App：分析确认 filter 是白名单精确匹配，系统进程注入是 4.0.23.0 既有设计、报告无异常；为稳妥去掉 Executables 里多余的 Aweme/aweme（抖音靠 Bundle ID 已能注入，报告25证实），保留 pasted/kbd。
>
> 4.0.23.23 变更（主页打赏入口）：用户要求主页最下面加打赏入口。HBRootListController 的 hb_reloadContent 末尾新增 section（footer「如果觉得好用，欢迎打赏支持作者」）+ hb_donateRow（粉色 heart.fill 图标 + 「打赏作者」+「微信/支付宝」详情），点击 hb_showDonate 弹 ActionSheet，显示「复制微信号：18523869023」「复制支付宝：18523869023」，点击写入 UIPasteboard 并提示已复制。账号微信/支付宝同号 18523869023。
>
> 4.0.23.22 变更（X 检测提到面板识别之前）：报告 24 显示 app-gotreq 正常但 X 检测零输出——根因：HBCommentPanelClose 排在 HBDouyinFindCloseX 之前，平板端它对 comment 面板点了非关闭控件却返回 YES 直接 return，X 检测没机会跑（解释「评论关不掉」）。修复：抖音返回链顺序改为 图片→X检测→评论面板。另：iOS 无 CFNotificationCenterGetDistributedCenter（macOS API），偏好域跨 App/SB 沙盒隔离读不到，文本回传通道撤销，保留 app-xhit/app-xlow 固定通知诊断。
>
> 4.0.23.21 变更（文本回传通道）：报告 21 仍无 app-xhit/app-xlow，需看候选详情与面板命中状态。Darwin 通知不带数据，新增 HBShareTextToSB：App 写共享域 com.dafeiyu.homebackring.share 后发 text-ready 通知，SB 监听读取 DouyinX/X候选清单 与 DouyinPanel(comment-panel-close YES/NO) 写诊断。X 检测回传 top12 候选（类名/位置/尺寸/label/id/分数）。用于一次定位：是面板提前返回还是 X 候选找不到。
>
> 4.0.23.20 变更（X 检测重写 + 候选回传）：报告 20 确认 app-injected/app-gotreq 都有（抖音确实注入+收到请求），但无 app-xhit/app-xlow → HBDouyinFindCloseX 连候选都没找到。根因：旧实现 `!v.userInteractionEnabled` 会跳过整个子树（父视图关交互时子按钮访问不到）；位置硬限制 x>70%屏宽/y<22%屏高；尺寸 10~60。重写：全屏遍历8~90pt小控件、不因父交互关闭跳过子树、X/关闭语义+12分、×/✕/X子label+10、位置仅加分不设门槛；新增 douyin-x-candidate 记录最佳候选、app-xlow 回传分数不足候选给 SB。门槛8。
>
> 4.0.23.19 变更（诊断回传通道 + X 放宽）：报告 16/18/19 显示第三方 App（抖音）从没有 app-loaded/back-req，但 com.apple.* 系统 App 有——推断第三方沙盒写不了 com.dafeiyu.homebackring.diag 域，导致诊断丢失，app-loaded 缺失≠没注入（固态抖音正常却也无 app-loaded 为证）。加 SB 回传通道：App 侧注入/收到请求/X命中时发 Darwin 通知（com.dafeiyu.hb.app-injected/gotreq/xhit），SB 监听并写诊断（带前台 bundle id）。X 检测放宽：位置特征直接+6分、门槛不变8（纯右上位置候选可过），新增 douyin-x-low 记录分数不足的候选。filter 已在 4.0.23.18 加 Executables Aweme/aweme。
>
> 4.0.23.18 变更（iPad 抖音 filter 简化）：报告 18（iPad7,5 / iOS15.0 / rootless）显示抖音 com.ss.iphone.ugc.Aweme 仍只有 sb-backreq、无 app-loaded——filter 里 ID 明明在（deb 里 plutil 确认），但 iPad 的注入框架没匹配。SE3 同样 filter 能注入、iPad 不行，怀疑 rootless iOS15 的 ElleKit 对 Bundles+Executables+Classes 多键 filter 解析不同（当 AND）。简化 filter 为只保留 Bundles 白名单（去掉 Executables(pasted/kbd) 与 Classes(UIKeyboardImpl)）。注意区别于 4.0.23.4 的 Filter={} 全注入（那个导致其他软件不行），本次保留白名单。提醒用户装后完全杀掉抖音重开再测。
>
> 4.0.23.17 变更（平板抖音评论：优先找 X 关闭按钮）：4.0.23.16 固态端抖音已正常（filter 生效），但平板横屏评论面板仍关不掉——HBCommentPanelClose 依赖类名含 comment，平板分屏布局识别不到。按用户建议改为「先检测屏幕叉号」：新增 HBDouyinFindCloseX，仅抖音、遍历视图树找右上角(x>70%屏宽,y<22%屏高,10~60pt)有明确 X 语义/外观(accessibility close/关闭/子label ×/✕/X/close图片名)的控件点击，score>=8 才点（避免误触分享）。接在 HBCommentPanelClose 失败后。诊断事件 douyin-x 记录命中的类名与分数。
>
> 4.0.23.16 变更（抖音修复 + 诊断加设备信息）：报告 16/17 显示两端抖音都只有 sb-backreq、无 App 侧事件、无 douyin-tree——App 侧 dylib 根本没进抖音！两端 Bundle ID 不同：SE3=com.ss.iphone.ugc.aweme.mobile，iPad=com.ss.iphone.ugc.Aweme；当前 filter 是 4.0.23.12 恢复的窄版，没有抖音。之前的「评论能关/图片能关」都是抖音原生行为，插件返回在抖音从未生效。修复：filter 加这两个真实抖音 ID；并针对抖音把 HBTriggerAppTapGesture（关图片）提到 HBCommentPanelClose（关评论面板）之前，避免固态端评论面板抢先吃掉图片关闭。另用户建议诊断加设备信息：reportText 头部新增 [设备信息] 段（机型 hw.machine / Home键类型 / iOS 版本 / 越狱环境 roothide-rootless-rootful）。
>
> 4.0.23.15 变更（抖音诊断版）：用户要处理抖音评论两端表现不同（固态：评论正常但图片不能关；平板：评论关不掉但图片能关）。分析返回链：HBCommentPanelClose（类名含comment识别面板）在 HBTriggerAppTapGesture（关全屏看图）之前，固态端图片可能被评论面板抢先；平板横屏评论面板类名不含comment识别不到。为避免盲改，先加诊断：实现 HBDumpTree（原来是空的）+ 新增 HBDumpDouyinTree，在抖音返回时把 visTop/pres 类名与视图树写进诊断事件 douyin-tree（仅诊断开启时）。待用户导出两端报告后按真实类名精准修。
>
> 4.0.23.14 变更（恢复返回灵敏度）：4.0.23.13 删掉 HBBackWithRecovery 延迟块后闪退消失，根因确认。用户反馈连续返回不灵敏——因之前为防闪退把 App 侧防抖从 0.6 提到 0.9s，连按被挡。延迟块已删无需长防抖，恢复 3.19 原值 0.6s。SpringBoard 侧无防抖（已清）。
>
> 4.0.23.13 变更（App 侧弹栈回退到 3.19）：对比 3.19 源码发现返回执行端差异巨大——3.19 HBHandle 78 行、无配置读取、直接 HBPopNavChain；4.0 186 行、含 HBBackWithRecovery（转场检查+0.45s延迟重试+0.4s后验证页面+强制退栈/恢复根页）。用户要求只删这段复杂恢复逻辑看结果。改：`HBBackWithRecovery` 简化为直接 `return HBPopNavChain(visTop);`，辅助函数（HBBackTransitionBusy/HBBackFindNav/HBBackForcePop/HBBackSendCustomActions/HBBackWebViewGoBack/HBBackTabBarPop/HBBackDismissRootThenPop/gBackFailCount）加 unused 标记保留（Theos -Werror）。改前完整源码备份在 `HomeBackRing-4.0.23.12-备份-改前.zip`。
>
> 4.0.23.12 变更（回退闪退修复与新增 App）：用户反馈 4.0.23.11 仍闪退，要求删掉所有修复闪退的东西、并怀疑是后来加的 QQ/抖音导致，恢复之前的。回退：删除 Tweak.xm 的连按暂停策略（gTouchTimes/gPausedUntil/sb-touch-pause），hbPostBackRequest 恢复原始无防抖；appside filter 恢复 4.0.23.0 窄版本（去掉 mqq/qqlite/qqhd、酷安/B站/抖音/知乎/微博，保留 com.tencent.qq/mobileqq 等核心）。保留 CFPreferencesAppSynchronize（修禁用开关，非闪退修复）与机械长按 0.2s。回到 4.0.23.5 之前的稳定基线。
>
> 4.0.23.11 变更（连按暂停策略 + 禁用开关修复）：用户反馈仍闪退，要求改方案——删除固定 1.2s 防抖，改为「0.9 秒窗口内连续触碰 >=3 次 → 暂停返回 2 秒后恢复」（gTouchTimes 滑动时间戳 + gPausedUntil，诊断 sb-touch-pause）。另用户反馈 App 适配页的「禁用」等开关没用：① filter 补常用 App（酷安 com.coolapk.app、B站 tv.danmaku.bili/biliblue、抖音 AwemeInHouse、知乎、微博）② App 侧 HBConfigValue 加 CFPreferencesAppSynchronize，确保读到设置页刚写的值。
>
> 4.0.23.10 变更（视频确认 SE3 固态端连按闪退）：用户发视频（iPhone SE3 固态 Home 键）演示快速「碰环返回→点开 App→再碰环」反复操作导致闪退。该设备是固态压感（非机械），闪退在 hbTouchEnded 的 0.18s 延迟块连按累积。把 SpringBoard 侧 gLastBackReq 防抖 0.9→1.2s（App 侧维持 0.9s），覆盖「点开 App 需 0.5-1s」期间，确保连按只发一次通知、App 转场未稳时不再触发。防抖放发通知前最末端最有效。
>
> 4.0.23.9 变更（连按闪退二次加固 + 设置页异常修复）：报告 15 显示用户描述「连续点按屏幕和返回、重复连续点就闪退」，酷安/B站只有 sb-backreq 无 back-req。根因推断：SpringBoard 侧 `hbTouchEnded` 的 0.18s 延迟块在连按时累积、多个通知叠加。加 `gLastBackReq` 0.9s 防抖（SpringBoard 侧只发一次通知）。另修复报告里 19:57 的设置页异常：HBUIHelper fallback reloadData 假设有 tableView，但 HBAdapterStatusController 是自绘 PSViewController 没有 tableView → 改 respondsToSelector 检查。
>
> 4.0.23.8 变更（修连按闪退 + 机械长按加快）：用户反馈所有 App 连按几次闪退、机械长按太久。闪退根因（推断）：最近两版加的 `HBTapQQCornerBack`/`HBTopRightClose` 两个盲点 UIControl 兜底误触；且 `HBBackWithRecovery` 转场忙时的 0.45s 延迟 pop 无 pending 标记，连按会排队多个重试叠加。修复：删除两个盲点兜底函数及调用（回到 4.0.23.5 稳定公共链）；加 `gBackRetryPending` 保证同时只有一个延迟重试；App 侧防抖 0.6→0.9s。机械长按阈值 0.35→0.20s、超时 1.5→1.2s。抖音评论/图片问题暂不动（用户选择先出稳定版）。确认两端返回逻辑本就同步：碰环与机械短按都走 hbPostBackRequest→同一 Darwin 通知→App 侧同一返回链。
>
> 4.0.23.7 变更（图标修复 + 抖音评论区兜底）：用户反馈图标在设置里变成红色横条——根因是去水印返回 JPEG 但扩展名是 .png，且 `sips -c` 裁剪该 JPEG 产生红色花屏。改用 Swift CoreGraphics（CGImageSourceCreateImageAtIndex + cropping + CGImageDestination）居中裁正方形并缩放输出真 PNG，图标恢复正常。抖音平板评论区与主界面同图层（类名不含 comment，现有 HBCommentPanelClose 识别不到），新增 `HBTopRightClose`：抖音 bundle 常规返回失败后点右上角区域(x>60%屏宽,y<20%屏高,<=50pt)的 UIControl（评论面板 X 按钮）。
>
> 4.0.23.6 变更（文档补全机械键 + QQ 消息页兜底 + 用户图标）：用户指出使用说明/软件包详情还写着「机械键不适用」，补全为双模式（固态碰环 + 机械短按/长按/锁屏进主页），control Description 与 HBHelpController 使用说明同步。QQ 图片可返回但消息页不行（自绘导航栈、返回按钮是无文字“<”箭头无 label）：新增 `HBTapQQCornerBack`，QQ bundle 且常规返回链走空后点左上角导航区的 UIControl。图标改用用户提供的图（浅绿圆角底+绿色圆环白箭头），去「豆包AI生成」水印、裁正方形、29/58/87 三档。
>
> 4.0.23.5 变更（回退 filter + 图标换成纯圆环）：4.0.23.4 的全注入诊断版（`Filter = {}`）导致其他软件也不正常，按用户要求回退到 4.0.23.3 的窄 filter（Bundles + Executables(pasted/kbd) + Classes(UIKeyboardImpl)）。图标改为透明背景、只有一个绿色渐变圆环+深绿返回箭头、圆环占满无方块底无留白边（之前的圆角方块底被系统裁成圆形只剩环），29/58/87 三档。另：用户与豆包确认 QQ 横屏个人页禁用系统侧滑返回且用自研导航栈不走原生 pop，竖屏正常——这是 QQ 自身行为，非插件问题。
>
> 4.0.23.4 变更（QQ 诊断版 + 图标圆角修正）：报告 14 显示 QQ（com.tencent.mqq，rootless 无黑名单）只有 sb-backreq、连 app-loaded 都没有，说明 App 侧 dylib 没加载进 QQ。此前 filter 虽含 com.tencent.mqq 但仍不匹配，疑似 rootless(ElleKit/Substitute) 对多键 filter 的解析问题。按用户选择改为「全 App 注入诊断版」：appside filter 设为 `Filter = {}` 空条件（注入所有进程，代码内已有 SpringBoard/druid 防护）。若此版 QQ 能返回即确认 filter 匹配问题，下版收窄。图标重做为绿色圆角矩形底 + 中央留白圆环箭头（避免被系统裁成圆形只剩环），29/58/87 三档。
>
> 4.0.23.3 变更：重画设置图标（绿色渐变圆环+返回箭头，29/58/87 三档）；更新 README（双模式/Home 键识别/隐根黑名单说明）与 RELEASE-4.0.23.md；App filter 补 com.tencent.qqlite/com.tencent.qqhd 并恢复 app-loaded 诊断事件，用于判断 QQ 不返回是 filter 未命中还是隐根黑名单。
>
> 4.0.23.2 变更（四项修复）：① QQ 不能返回根因：报告 12 显示机械短按发出 sb-backreq 但 QQ 无 back-req，filter 用的是 com.tencent.mobileqq，而 QQ 新版是 com.tencent.mqq → appside filter 加 com.tencent.mqq。② 自动识别在固态仍误判：新增共享 `HBDeviceInfo`（hw.machine 机型白名单），Tweak 与功能自检页统一用同一套判定；固态白名单 iPhone9,x/10,x/12,8/14,6/14,7，Face ID（model>=10）非机械。③ 机械模式锁屏时短按进主页：HPSuppressForUp 加 HPDeviceLocked()（SBLockStateAggregator.lockState / isLocked），锁屏走 home 放行原生 up。④ 高级页「重启 SpringBoard」只发 killall 有时失效：改为先发 `com.dafeiyu.homebackring.respring` Darwin 通知再 killall（与首页一致）。
>
> 4.0.23.1 变更（修复自动识别误判）：用户反馈自动识别在固态 Home 键上误判成机械。根因：固态设备（iPhone 7/8/SE2/SE3，Taptic 模拟按压）同样有 `initialButtonDown:` 方法与 `initialButtonDownGestureRecognizer` 属性，探测方法存在性会恒判为机械。改为 sysctl `hw.model` 机型判断：iPhone9,x（iPhone7）及以后一律非机械（走碰环），iPhone6,x~8,x（5s/6/6s/SE1）机械；iPad8,x（Pro 2018）以后无 Home 键返回非机械。机型读不到时才退回方法探测兜底。手动三选一不变。
>
> 4.0.23.0 变更（融合机械式 Home 键）：把 HomeBackRing 1.0 的机械按压识别融合进 4.0。新增 `HBMechanicalHome.h/.m`：运行时探测 `SBHomeHardwareButton.initialButtonDown:` / 配置 `initialButtonDownGestureRecognizer` 判断机械 Home 键；机械方案 hook initialButtonDown:/initialButtonUp:/singlePressUp:/_singlePressUp:/longPress:，短按(<0.35s)调用 backBlock→hbPostBackRequest（走 4.0 App 侧返回链），长按(>=0.35s)拦 Siri 放行 home，>1.5s 超时强制回主页，防抖 0.6s、一次按压只判一次。两套方案按运行时探测/手动设置二选一启用，避免同 selector hook 互相覆盖：机械模式不创建碰环 vibration 识别器、不装 press/native hook；碰环模式保持原 4.0。新增配置 `DetectMode`（0自动/1机械/2碰环），设置→快速设置→返回行为→「Home 键识别」三选一，改完需 respring。返回执行统一走 4.0 的 App 侧链，通知名不变。
>
> 4.0.22.22 变更（收尾：彻底移除手势兜底）：报告 11 证明隐根黑名单下 SpringBoard 看不到 TIM 进程与界面（PID 四来源全 0、systemWide hit-test 20 点全失败），且 hit-test 导致屏幕卡死。全量移除 AX 模块（HBAXBack.h/.m）、IOHIDEvent 合成滑动、`backack` 令牌回执、`InjectedApps`/`app-loaded` 注册表、设置页「无注入应用手势兜底」入口与控制器、`GestureFallbackApps`/`SystemGestureFallback` 配置键。SpringBoard 恢复为识别碰环→发 Darwin 通知→App 侧执行返回；保留 `sb-backreq` 诊断。黑名单 App 需自行用手指边缘滑动返回，或移出隐根黑名单。
>
> 4.0.22.21 变更（system-wide 绕开 PID）：PID 在 SpringBoard 侧的可靠性始终不确定，新增不依赖 PID 的路径：`AXUIElementCreateSystemWide()` 拿到系统级根元素，直接用 `AXUIElementCopyElementAtPosition` 在屏幕左上角 4×5=20 个候选点 hit-test，命中元素就 `AXPress`。把 hit-test 抽成 `hitTestBackOnRoot:`，PID 可用时对 appElement、PID 不可用时对 systemWide 都试一遍。诊断加 `sysWide` 符号状态。
>
> 4.0.22.20 变更（PID 根因修复）：报告 9 显示 setClient=1 已修好，但 `AXFrontBoardFocusedAppPID()` 返回 -301470511（负数大值，不是 PID），卡住了整个流程。改为主用 SBApplication 的 `_pid` ivar 直接读取（ivar_getOffset），优先级 ivar > KVC > pid 消息 > AXFrontBoard，全部过滤到 0<pid<100000；诊断串记录 ax/ivar/kvc/msg 四个来源的实际值。
>
> 4.0.22.19 变更（AX 两处修复）：报告 8 显示 `pid=0`、`setClient=0`，其余符号全加载成功。修复 1：PID 获取加三级兜底——`AXFrontBoardFocusedAppPID()`（从 AXFrontBoardUtils.framework dlsym）、`[app valueForKey:@"pid"]` KVC、直接 `pid` 消息；并校验前台 Bundle ID 与请求目标一致。修复 2：`__AXSetRequestingClient` 符号名按 iOS 版本试 4 个候选（`__AXSetRequestingClient` / `_AXSetRequestingClient` / `AXSetRequestingClient` / `_AXSetAXRequestingClient`），`AXOverrideRequestingClientType` 试 3 个候选。诊断串补 front bundle 与 setClient 状态。
>
> 4.0.22.18 变更（AX 诊断增强）：报告 7 全是 `sb-ax-miss` 但无细节。新增 `HBAXBack.lastDiagnostic`，把 AXRuntime 符号加载状态、前台 pid、appElement、遍历节点数/带 frame 数/是否找到/按钮 frame 全部写进 `sb-ax-miss` 诊断事件；同时新增 `sb-ax-ok`。功能增强：找到元素后优先 `AXUIElementPerformAction(AXPress)` 直接触发，失败才坐标点击；树里找不到时在左上角 16 个候选点做 `AXUIElementCopyElementAtPosition` hit-test 并尝试 AXPress。新增 dlsym 符号 `AXUIElementPerformAction`、`AXUIElementCopyElementAtPosition`（iOS ABI：应用元素、out 元素、x、y）。
>
> 4.0.22.17 变更（AX 跨进程方案）：用户要求试 AX 私有接口。参考 witchan/ios-mcp：dlopen `/System/Library/PrivateFrameworks/AXRuntime.framework/AXRuntime`，dlsym `AXUIElementCreateApplication` / `_AXUIElementCreateAppElementWithPid`、`AXUIElementCopyAttributeValue`、`__AXSetRequestingClient`（设为 2 伪装 XCTest）、`_AXOverrideRequestingClientType`、`kAXXCAttributeFrame/Label/Children/ElementType` 符号；数字 children 属性 5001 后备。新增 `HBAXBack` 类遍历前台 App 元素树（最多 600 节点）找左上角/返回标签按钮的 AXFrame，转成逻辑点后由 SpringBoard 在坐标合成点击。失败则回退原边缘滑动。诊断新增 `sb-ax-tap` / `sb-ax-miss`，并用 NSLog 输出 AXRuntime 符号加载状态供系统日志排查。
>
> 4.0.22.16 变更：用户确认手指边缘滑动可返回，但合成手势仍被识别成滚动。给 move/up 事件的父事件加 Position 位（0x27），并调用 `BKUserEventTimer userEventOccurred`/`userEventOccurredOnDisplay:` 通知系统有真实输入；起点 x=0.5pt、y=0.5、停 100ms、16 步 ×10pt、每步 20ms。
>
> 4.0.22.15 变更：合成边缘手势参数调优。报告 6 已确认兜底正确触发（`sb-gesture-trigger` + `sb-gesture-fallback`），但滑动被 App 识别成普通滚动、表现为「回到顶部」。改为起点 x=1pt、按下后停顿 80ms、12 步 ×12pt、每步 25ms 慢移，尽量符合 `UIScreenEdgePanGestureRecognizer` 的识别条件。若目标 App 用手指从边缘滑也不能返回，则它根本不走系统边缘返回手势，此方案对它无效。
>
> 4.0.22.14 变更（关键修复）：报告 5 显示 TIM/京东只有 `sb-backreq` + `sb-gesture-skip`，却没有 `app-loaded`/`back-req`——回执实际来自被注入的键盘进程 `com.apple.kbd`。改为带令牌回执：SpringBoard 写 `BackReqToken`/`BackReqBundle`，只有 Bundle ID 匹配的前台 App 才写 `BackAckToken`/`BackAckBundle` 并发 `backack`；0.45 秒后校验令牌与包名，都匹配才算 App 侧已注入，否则触发手势兜底。新增诊断 `sb-gesture-trigger` 记录未回执详情。
>
> 4.0.22.13 变更：手势兜底页面改为只列「检测到的黑名单 App + 已手动开启的 App」，并挪到「应用管理」页表头入口；支持手动添加 Bundle ID。合成触摸改用 `BKSHIDEventSetDigitizerInfo` 打 contextID + `_enqueueHIDEvent:` + IOHIDEventSystemClientDispatchEvent 三路投递，读配置前 `CFPreferencesAppSynchronize`，诊断事件记录 senderID 与前台 App。
>
> 4.0.22.12 变更（按 App 系统手势兜底）：新增 `HBGestureFallbackController` 独立页面，列出已安装 App 并标注「隐根黑名单 / 已注入 / 未检测到注入」，每个 App 独立开关写入 `GestureFallbackApps`。SpringBoard 只在对应 App 开关开启且 0.45 秒内没收到 App 侧 `backack` 时，注入 IOHIDEvent 合成一次左边缘右滑；不影响其他应用。App 侧维护 `InjectedApps` 持久注册表供设置页判断。隐根黑名单尝试读取 `RootHideConfig.plist` 的 `appconfig`，读不到时用「未检测到注入」提示。
>
> 4.0.22.11 变更（TIM 注入修复）：用户报告 11 次 `sb-backreq` 但零 `back-req`，证明 SpringBoard 识别与通知正常，问题在 App 侧未注入。appside filter 显式加入 `com.tencent.tim` 等腾讯 Bundle ID；App 侧 constructor 写 `app-loaded` 事件，下次报告可直接确认 dylib 是否加载。不是 TIM 与 iOS 不兼容，也不是碰环识别问题。
>
> 4.0.22.10 变更（诊断补强 + 更多返回兜底）：报告显示诊断已开但 App 侧零事件，说明需要区分「SpringBoard 没识别碰环」与「App 侧没收到通知」。SpringBoard 侧 `hbPostBackRequest` 现在在发 Darwin 通知前写 `sb-backreq` 事件（含前台 App bundle id）；App 侧在 `HBHandle` 最开头收到通知即写 `back-req`，配置闸门之前也能看到。新增四类返回兜底：`setViewControllers` 强制退栈 / TabBar 选中页导航栈 / 自定义返回选择器（goBack:、backButtonClicked:、onBack: 等）/ WKWebView·UIWebView `goBack` / 先 dismiss 根模态再 pop。
>
> 4.0.22.9 变更（TIM 返回卡死修复）：App 侧返回链加入自愈。依据 WWDC24 过渡时序与 UIKit 导航规则，pop 在转场中（`transitionCoordinator` / `isMovingFromParentViewController` / `isBeingDismissed`）会被忽略；QQ/TIM 等自定义导航控制器又可能重写 `popViewControllerAnimated:`，导致设置页返回失败后回聊天页也失效、只能杀进程。新逻辑：转场中延迟 0.45s 重试 → pop 后 0.4s 回读页面是否变化 → 未变化则 `setViewControllers:` 强制移除栈顶（绕过自定义 pop）→ 连续两次失败恢复到导航根页。App 侧每步写入真实诊断事件（`back-req` / `back-pop` / `back-busy` / `back-force` / `back-reset-root`），便于导出报告定位。
>
> 4.0.22.8 变更：首页改为截图风格（居中应用图标 + 大标题 + 「HomeBackRing By 大飞鱼」署名 + 独立圆角卡片 + SF Symbols 图标 + 右箭头）；诊断与日志页新增反馈邮箱 3449919932@qq.com，点击调起 mailto 并预填机型/系统/越狱环境；使用说明新增「反馈时请提供」清单；control Description 删除全部版本更新日志，改为简短说明。
>
> 4.0.22.7 变更：首页入口调整为 快速设置（内含返回行为）/ 应用管理（直接进 App 列表，无中间二级页）/ 广告跳过 / 诊断与日志 / 高级 / 使用说明；重写 `HBHelpController` 文案以匹配新结构，使用说明移入首页；手动添加 Bundle ID 移到高级页。
>
> 4.0.22.6 变更：功能自检页 `PSTitleValueCell` 右侧值不渲染，改为在 `cellForRowAtIndexPath:` 中写 `detailTextLabel`；设置首页只剩 6 个总入口（快速设置 / 返回行为 / 应用管理 / 广告跳过 / 诊断与日志 / 高级），具体开关在二级 `HBSettingsGroupController`，App 详情与页面规则为三级；所有返回模式文案去掉「3.19」字样。
>
> 4.0.22.5 变更：`HBAppListController` 改为自绘 `PSViewController + UITableView`，修复从首页点击「App 适配」闪退；新增独立 `HBAdSkipController`（全局开关 + 7 类广告场景开关/识别依据/应对方法/误触风险 + 每 App 覆盖 + 命中记录），App 侧按 `AdScenarios` 分场景执行；功能自检页加入可执行测试（偏好热加载回读、诊断存储写入、键盘收起、导航返回）。
>
> 4.0.22.4 变更：搜索与清空记录改为延迟安全刷新（`HBUIHelper`），异常写入诊断域并可在导出报告看到；广告跳过增加广告容器/倒计时识别、排除网页/视频/登录/看图上下文、每 App 关闭开关与命中记录；新增「功能自检」页，按真实文件/偏好/诊断数据判断状态。
>
> 4.0.22.3 变更：修复 App 列表搜索闪退（恢复 `searchApps:` 选择器、搜索回调合并到下一 runloop）；移除黑名单功能（UI、配置键、注入侧判断与控制器文件）；碰环记录支持左滑单条删除与“清空记录”按钮。下文关于黑名单的描述为历史记录，已不再适用。

> 4.0.4 追加修复：SpringBoard 误注入（诊断显示 druid）、设置页 PSTitleValueCell/PSListLink 空白、App 列表缺 TrollStore 应用、原生优先抢跑。详见 RELEASE-4.0.md。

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
  - `HB4RootListController`：设置首页改为 `PSViewController` 自绘（`UIScrollView + UIStackView`），不依赖 PSSpecifier；总开关、全局模式、应用入口、诊断、导入导出、恢复默认、重启 SpringBoard
  - 其余子页仍是 `PSListController` + 代码构建 specifier，尚未迁移到自绘 UI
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

## 机械按压式 Home 键：返回指令抓取结论（4.0.22.4 调研）
- 机械 Home 键没有电容覆盖检测，只有硬件按压事件，**无法复刻「碰环」判定**；只能做「按键触发返回」的替代功能。
- 事件链：IOKit HID → `SBHomeHardwareButton` / `SBHomeButton`（iOS 版本相关）→ `-handlePress:` / `-pressDown` / `-pressUp` → `SBUIController` 的 `-handleHomeButtonDown:` / `-handleHomeButtonUp:` → `-doHome` / `-doSwitcher`。`doHome` 是回主屏，不是 App 内返回。
- 可行做法：在 SpringBoard 侧 hook 上述按钮事件方法（或 `SBHomeHardwareButtonGestureRecognizerConfiguration` 创建出的 recognizer），识别特定按压组合后通过 Darwin 通知发给 App 侧；App 侧收到后执行 `popViewControllerAnimated:` / `dismissViewControllerAnimated:`。短按/双击/长按必须保留原生行为，不能改成返回。
- 参考实现：Homer（iOS 7）通过 libactivator 的 Home 键事件监听并 `setHandled:YES` 阻止默认行为；现代 iOS 需按实际 SpringBoard 头文件/Frida 动态验证具体选择器，不能照搬 SE3 的碰环代码。
- 结论：若用户设备是 iPhone 6s / SE1 等机械 Home 键，本项目应单独设计「硬件按键适配器」并实机验证，不建议直接改现有 `Tweak.xm` 的碰环识别链。

## 未做 / 待实机
- M3 适配器（WeChatPhoto / WeChatChat / Coolapk / DouyinComment）
- M4 完整窗口/控制器链 dump、失败快照 5 份
- 实机验收 13 项（需要 iPhone SE3 / iOS 16.1 / rootHide）
