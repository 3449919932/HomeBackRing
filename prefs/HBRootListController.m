// HomeBackRing 4.0 — 设置首页
#import "HBRootListController.h"
#import "HBConfig.h"
#import <spawn.h>
#import <unistd.h>

extern char **environ;

// 沙盒内 system() 不可用；用 posix_spawn 直接拉起 killall（多路径兜底）
static BOOL HBRespring(void) {
	char *argv[] = { (char *)"killall", (char *)"-9", (char *)"SpringBoard", NULL };
	const char *paths[] = { "/usr/bin/killall", "/var/jb/usr/bin/killall", "/bin/killall", NULL };
	pid_t pid = 0;
	for (int i = 0; paths[i]; i++) {
		if (posix_spawn(&pid, paths[i], NULL, NULL, argv, environ) == 0) return YES;
	}
	if (posix_spawnp(&pid, "killall", NULL, NULL, argv, environ) == 0) return YES;
	return NO;
}

@implementation HB4RootListController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"HomeBackRing";
}

- (id)specifiers {
	if (_specifiers == nil) {
		_specifiers = [[self loadSpecifiersFromPlistName:@"Root" target:self] mutableCopy];
	}
	return _specifiers;
}

// 兜底：即使 PreferenceLoader 的 PostNotification 没发 Darwin 通知，也保证热加载
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
	[super setPreferenceValue:value specifier:specifier];
	[HBConfig postSettingsChanged];
}

#pragma mark - 手动添加

- (void)manualAddBundleId:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"添加 Bundle ID"
	                                                              message:@"输入要单独配置的 App Bundle ID（例如 com.tencent.xin）"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
		tf.placeholder = @"com.example.app";
		tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
		tf.autocorrectionType = UITextAutocorrectionTypeNo;
	}];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	__weak typeof(self) weakSelf = self;
	[alert addAction:[UIAlertAction actionWithTitle:@"添加" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
		NSString *bid = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		if (!bid.length || ![bid containsString:@"."]) {
			[weakSelf hb_alert:@"Bundle ID 无效" message:@"需要形如 com.example.app 的完整 Bundle ID。"];
			return;
		}
		NSMutableDictionary *profile = [HBConfig mutableProfileForBundle:bid];
		[HBConfig setProfile:profile forBundle:bid];
		[weakSelf hb_alert:@"已添加" message:[NSString stringWithFormat:@"%@ 已加入 App 配置，可在“App 适配”里继续调整。", bid]];
		[weakSelf reloadSpecifiers];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 诊断

- (void)shareDiagnostics:(id)sender {
	NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"HomeBackRing-4.0-诊断报告.txt"];
	NSString *text = [HBDiagnostics reportText];
	NSError *err = nil;
	[text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&err];
	if (err) {
		[self hb_alert:@"导出失败" message:err.localizedDescription];
		return;
	}
	[self hb_shareFile:[NSURL fileURLWithPath:path]];
}

- (void)clearDiagnostics:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空诊断记录"
	                                                              message:@"会删除最近的事件与日志，不影响任何设置。"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	__weak typeof(self) weakSelf = self;
	[alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
		[HBDiagnostics clear];
		[weakSelf hb_alert:@"已清空" message:nil];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 配置

- (void)resetAllSettings:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复默认设置"
	                                                              message:@"会清空所有 App 配置、页面规则与黑名单，返回 3.19 默认行为（启用、通用模式、未知 App 通用）。"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	__weak typeof(self) weakSelf = self;
	[alert addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
		[HBConfig resetAll];
		[weakSelf reloadSpecifiers];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 重启

- (void)respringNow:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"重启 SpringBoard"
	                                                              message:@"屏幕会短暂黑屏，正在使用的 App 会退出。确定现在重启？"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	[alert addAction:[UIAlertAction actionWithTitle:@"重启" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
		if (!HBRespring()) {
			UIAlertController *fail = [UIAlertController alertControllerWithTitle:@"无法自动重启"
			                                                          message:@"没有找到可用的 killall。请用 Filza 或终端执行 killall -9 SpringBoard。"
			                                                   preferredStyle:UIAlertControllerStyleAlert];
			[fail addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
			[self presentViewController:fail animated:YES completion:nil];
		}
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 工具

- (void)hb_alert:(NSString *)title message:(NSString *)message {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)hb_shareFile:(NSURL *)url {
	UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
	if (activity.popoverPresentationController) {
		activity.popoverPresentationController.sourceView = self.view;
		activity.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
	}
	[self presentViewController:activity animated:YES completion:nil];
}

@end
