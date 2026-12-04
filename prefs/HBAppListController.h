#import <Preferences/Preferences.h>

// 自绘表格版：不依赖 PSListController 的 specifier 渲染与 reload 链，
// 避免从设置首页点进「App 适配」时因表格状态冲突闪退。
@interface HBAppListController : PSViewController <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>
@end
