// HomeBackRing 4.0.22.4 — 设置页通用安全刷新
#import <Preferences/Preferences.h>

@interface HBUIHelper : NSObject

// 把「重建 specifier + reload」推到下一个 runloop，避免 UITableView 正在
// 处理编辑/搜索/单元格回收时 reloadData 造成状态不一致闪退。
// rebuildBlock 为 nil 时只做 reload。
+ (void)reloadController:(PSListController *)controller rebuild:(void (^)(void))rebuildBlock;

// 捕获真实异常并写入诊断域，便于自检页和导出报告定位闪退。
+ (void)logException:(NSException *)exception context:(NSString *)context;

// 取 App 图标，私有 API 失败时返回 nil，绝不让设置页崩。
+ (UIImage *)hb_safeIconForBundleId:(NSString *)bundleId;

@end
