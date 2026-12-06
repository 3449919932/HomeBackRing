#import <Preferences/Preferences.h>

// 自绘表格，跟 HBAppListController 一样用 PSViewController，
// 避免 PSListController 自带的 tableView 属性冲突。
@interface HBSpecialAppsController : PSViewController
@end
