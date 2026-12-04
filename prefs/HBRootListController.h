// HomeBackRing 4.0 — 设置首页
#import <Preferences/Preferences.h>

// 不继承 PSListController：该设备上 PSSpecifier 渲染链不可用。
// 页面完全自绘（UIScrollView + UIStackView），只借用 Settings 的导航外壳。
@interface HB4RootListController : PSViewController
@end
