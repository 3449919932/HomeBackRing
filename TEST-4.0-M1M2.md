# HomeBackRing 4.0 — M1/M2 测试报告

日期：2026-12-02
范围：配置框架 + 设置页（不含 M3 适配器、M4 完整诊断）

## 自动化验证

| 项目 | 结果 | 说明 |
|---|---|---|
| Theos 编译（rootless） | ✅ | arm64 + arm64e fat dylib；prefs bundle fat |
| Theos 编译（roothide） | ✅ | 生成 `iphoneos-arm64e` deb |
| Root.plist / Info.plist / PreferenceLoader plist | ✅ | `plutil -lint` 全部 OK |
| HBConfig 单元测试 | ✅ 20/20 | macOS Foundation 环境，域替换为测试域 |
| deb 目录结构 | ✅ | rootless `/var/jb/...`；roothide 顶层 `Library/...`；含 bundle + 入口 plist |
| 默认值不改变 3.19 | ✅ | 启用 / 通用 / 未知 App 通用 / 适配器全开 / 原生优先关 |

## 单元测试覆盖（HBConfig）

- 默认启用、默认全局通用、默认未知 App 通用、默认不原生优先、默认诊断关
- 未知 App 安全模式开关生效
- Profile 模式（仅原生）生效
- 适配器默认全开；单独关闭 imageTap 后 native 仍开
- 页面规则命中 `WCImageFullScreen` → 安全停止；不命中回退 App 模式
- 黑名单优先级最高
- 全局“仅已配置 App 生效”：未配置 App 不动，已配置 App 跟随全局
- 黑名单读写、resetAll 恢复默认

## 实机验收（待 iPhone SE3 / iOS 16.1 / rootHide）

| # | 项目 | 结果 |
|---|---|---|
| 1 | 微信聊天 → 回聊天列表，不退出 App | ⬜ 待测 |
| 2 | QQ 聊天 → 同上 | ⬜ 待测 |
| 3 | 微信朋友圈看图 → 关闭图片 | ⬜ 待测 |
| 4 | 微信聊天图片 → 关闭 | ⬜ 待测 |
| 5 | 酷安看图 → 关闭；普通页逐级返回 | ⬜ 待测 |
| 6 | 抖音评论区 → 关闭 | ⬜ 待测 |
| 7 | Sileo → 逐级返回 | ⬜ 待测 |
| 8 | 设置 → 逐级返回，首页无动作 | ⬜ 待测 |
| 9 | 相册图片查看 → 关闭 | ⬜ 待测 |
| 10 | 指纹支付 → 不触发 | ⬜ 待测 |
| 11 | 正常按压 / 双击 / 长按 → 原生 | ⬜ 待测 |
| 12 | 未知 App → 安全停止（需打开“未知 App 安全模式”） | ⬜ 待测 |
| 13 | 关闭 / 卸载插件 → 恢复原生 | ⬜ 待测 |

## 设置页手测清单（待实机）

- 总开关关闭后碰环无请求（SpringBoard 侧）
- 黑名单 App 碰环完全无动作
- 单 App 改为“仅原生”后只 pop 导航栈
- 页面规则命中后按规则模式执行
- 修改后不重启 SpringBoard 生效
- 导入导出 plist 往返一致
- 诊断模式关 → 无记录；开 → 状态页出现事件
