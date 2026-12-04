// HomeBackRing 4.0.22.4 — 设置页通用安全刷新实现
#import "HBUIHelper.h"
#import "HBConfig.h"
#import "HBAppScanner.h"

@implementation HBUIHelper

+ (UIImage *)hb_safeIconForBundleId:(NSString *)bundleId {
	if (!bundleId.length) return nil;
	@try {
		return [[HBAppScanner sharedScanner] iconForBundleId:bundleId];
	} @catch (NSException *exception) {
		[self logException:exception context:@"HBAppScanner icon"];
		return nil;
	}
}

+ (void)logException:(NSException *)exception context:(NSString *)context {
	[HBDiagnostics logException:exception context:context];
}

+ (void)reloadController:(PSListController *)controller rebuild:(void (^)(void))rebuildBlock {
	if (!controller || !controller.isViewLoaded) return;
	__weak PSListController *weakController = controller;
	dispatch_async(dispatch_get_main_queue(), ^{
		PSListController *strong = weakController;
		if (!strong || !strong.view.window) return;
		@try {
			if (rebuildBlock) rebuildBlock();
			[strong reload];
		} @catch (NSException *exception) {
			[self logException:exception context:@"HBUIHelper reload"];
			// 最后兜底：自绘控制器没有 tableView，必须先检查，否则抛 unrecognized selector。
			if ([strong respondsToSelector:@selector(tableView)]) {
				@try {
					UITableView *tv = [strong performSelector:@selector(tableView)];
					if ([tv respondsToSelector:@selector(reloadData)]) [tv reloadData];
				} @catch (NSException *fallbackException) {
					[self logException:fallbackException context:@"HBUIHelper fallback reloadData"];
				}
			}
		}
	});
}

@end
