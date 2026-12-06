// HomeBackRing 4.0.22.6 — 设置首页的二级菜单页
#import "HBSettingsGroupController.h"
#import "HBConfig.h"
#import "HBUIHelper.h"
#import <spawn.h>
#import <unistd.h>
#import <AudioToolbox/AudioServices.h>

extern char **environ;
#ifdef __cplusplus
extern "C" void AudioServicesPlaySystemSoundWithVibration(SystemSoundID inSystemSoundID, id unknown, NSDictionary *options);
#else
extern void AudioServicesPlaySystemSoundWithVibration(SystemSoundID inSystemSoundID, id unknown, NSDictionary *options);
#endif

@interface HBSettingsGroupController ()
@property (nonatomic, copy) NSString *groupKey;
@end

@implementation HBSettingsGroupController

- (NSString *)hb_groupKey {
	if (self.groupKey.length) return self.groupKey;
	NSString *key = [self.specifier propertyForKey:@"hbGroupKey"];
	self.groupKey = [key isKindOfClass:[NSString class]] ? key : @"";
	return self.groupKey;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	NSString *key = [self hb_groupKey];
	NSDictionary *titles = @{
		@"quick" : @"快速设置", @"back" : @"返回行为", @"app" : @"应用管理",
		@"diag" : @"诊断与日志", @"advanced" : @"高级"
	};
	self.title = titles[key] ?: @"设置";
}

- (id)specifiers {
	if (_specifiers == nil) {
		_specifiers = [[self hb_buildSpecifiers] mutableCopy];
	}
	return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self hb_rebuild];
}

#pragma mark - 构建

- (PSSpecifier *)hb_group:(NSString *)title footer:(NSString *)footer {
	PSSpecifier *group = [PSSpecifier groupSpecifierWithName:title];
	if (footer.length) [group setProperty:footer forKey:@"footerText"];
	return group;
}

- (PSSpecifier *)hb_switchWithTitle:(NSString *)title key:(NSString *)key integer:(BOOL)integer {
	PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:title target:self
	                                                    set:@selector(hb_setSwitch:forSpecifier:)
	                                                    get:@selector(hb_getSwitch:)
	                                                 detail:nil cell:PSSwitchCell edit:nil];
	[row setProperty:key forKey:@"hbKey"];
	[row setProperty:@(integer) forKey:@"hbInteger"];
	return row;
}

- (PSSpecifier *)hb_buttonWithTitle:(NSString *)title action:(SEL)action {
	PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:title target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	row->action = action;
	row.buttonAction = action;
	return row;
}

- (PSSpecifier *)hb_linkWithTitle:(NSString *)title class:(NSString *)className {
	Class cls = NSClassFromString(className);
	PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:title target:self set:NULL get:NULL
	                                                  detail:cls cell:PSLinkCell edit:nil];
	return row;
}

- (NSArray *)hb_buildSpecifiers {
	NSMutableArray *specs = [NSMutableArray array];
	NSString *key = [self hb_groupKey];

	if ([key isEqualToString:@"quick"]) {
		[specs addObject:[self hb_group:@"总开关" footer:@"关闭后碰环完全不发返回请求；广告跳过的详细开关在独立模块里。"]];
		[specs addObject:[self hb_switchWithTitle:@"启用碰环返回" key:@"Enabled" integer:NO]];
		[specs addObject:[self hb_linkWithTitle:@"广告跳过（独立设置）" class:@"HBAdSkipController"]];

		[specs addObject:[self hb_group:@"返回行为" footer:@"这些选项决定碰环后怎么走返回链。"]];
		[specs addObject:[self hb_switchWithTitle:@"原生优先" key:@"PreferNative" integer:NO]];
		[specs addObject:[self hb_switchWithTitle:@"未知 App 安全模式" key:@"UnknownPolicy" integer:YES]];
		HBGlobalMode mode = (HBGlobalMode)[[HBConfig configValueForKey:@"GlobalMode"] integerValue];
		[specs addObject:[self hb_buttonWithTitle:[NSString stringWithFormat:@"返回模式：%@", HBStringFromGlobalMode(mode)] action:@selector(hb_selectGlobalMode:)]];
		NSInteger vibrate = [[HBConfig configValueForKey:@"BackVibrate"] integerValue];
		[specs addObject:[self hb_buttonWithTitle:[NSString stringWithFormat:@"碰环震动：%@", [self hb_vibrateName:vibrate]] action:@selector(hb_selectVibrate:)]];

		[specs addObject:[self hb_group:@"Home 键识别" footer:@"自动识别会探测设备有没有机械 Home 键；识别错了可手动强制指定，改完需重启 SpringBoard。"]];
		NSInteger detect = [[HBConfig configValueForKey:@"DetectMode"] integerValue];
		NSString *detectName = detect == 1 ? @"机械按压" : (detect == 2 ? @"碰环轻触" : @"自动识别");
		[specs addObject:[self hb_buttonWithTitle:[NSString stringWithFormat:@"识别模式：%@", detectName] action:@selector(hb_selectDetectMode:)]];
	} else if ([key isEqualToString:@"app"]) {
		[specs addObject:[self hb_group:@"按 App 配置" footer:@"默认所有 App 都可用；个别 App 有异常时再单独设置。"]];
		[specs addObject:[self hb_linkWithTitle:@"App 适配（自动发现）" class:@"HBAppListController"]];
		[specs addObject:[self hb_buttonWithTitle:@"手动添加 Bundle ID…" action:@selector(hb_manualAdd:)]];
	} else if ([key isEqualToString:@"diag"]) {
		[specs addObject:[self hb_group:@"诊断" footer:@"不确定功能是否正常时，先跑功能自检；反馈问题请附上诊断报告。"]];
		[specs addObject:[self hb_switchWithTitle:@"诊断记录（只观察）" key:@"Diagnostics" integer:NO]];
		[specs addObject:[self hb_linkWithTitle:@"功能自检" class:@"HBSelfCheckController"]];
		[specs addObject:[self hb_linkWithTitle:@"碰环 / 广告记录" class:@"HBAdapterStatusController"]];
		[specs addObject:[self hb_buttonWithTitle:@"反馈邮箱：3449919932@qq.com" action:@selector(hb_sendFeedback:)]];
		[specs addObject:[self hb_buttonWithTitle:@"分享诊断报告…" action:@selector(hb_shareDiagnostics:)]];
		[specs addObject:[self hb_buttonWithTitle:@"清空诊断记录" action:@selector(hb_clearDiagnostics:)]];
	} else if ([key isEqualToString:@"advanced"]) {
		[specs addObject:[self hb_group:@"配置" footer:@"改动即时生效；只有出现异常时才需要重启 SpringBoard。"]];
		[specs addObject:[self hb_buttonWithTitle:@"手动添加 Bundle ID…" action:@selector(hb_manualAdd:)]];
		[specs addObject:[self hb_buttonWithTitle:@"导入 / 导出" action:@selector(hb_importExport:)]];
		[specs addObject:[self hb_buttonWithTitle:@"恢复默认设置" action:@selector(hb_resetAll:)]];
		[specs addObject:[self hb_buttonWithTitle:@"重启 SpringBoard" action:@selector(hb_respring:)]];

	} else {
		[specs addObject:[self hb_group:@"未知分组" footer:@"请返回首页重新选择。"]];
	}
	return specs;
}

#pragma mark - 开关与模式

- (id)hb_getSwitch:(PSSpecifier *)spec {
	NSString *key = [spec propertyForKey:@"hbKey"];
	id value = [HBConfig configValueForKey:key];
	if ([value isKindOfClass:[NSNumber class]]) return @([value boolValue]);
	NSDictionary *defaults = @{ @"Enabled" : @YES, @"PreferNative" : @NO, @"UnknownPolicy" : @NO,
	                            @"Diagnostics" : @NO };
	return defaults[key] ?: @NO;
}

- (void)hb_setSwitch:(id)value forSpecifier:(PSSpecifier *)spec {
	NSString *key = [spec propertyForKey:@"hbKey"];
	BOOL integer = [[spec propertyForKey:@"hbInteger"] boolValue];
	[HBConfig setConfigValue:(integer ? @([value boolValue] ? 1 : 0) : @([value boolValue])) forKey:key];
}

// 返回震动档位：0=关 1=弱 2=中 3=强（对齐系统「主屏幕按钮触感反馈」1/2/3 三档）
- (NSString *)hb_vibrateName:(NSInteger)level {
	if (level <= 0) return @"关闭";
	if (level == 1) return @"弱（1）";
	if (level == 2) return @"中（2）";
	return @"强（3）";
}

- (void)hb_selectVibrate:(id)sender {
	UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"返回震动"
		message:@"碰环返回时给一次触感反馈，强度对齐系统「主屏幕按钮触感反馈」。机械 Home 键设备使用系统自带触感，不受此项影响。"
		preferredStyle:UIAlertControllerStyleActionSheet];
	__weak typeof(self) weakSelf = self;
	for (NSInteger i = 0; i <= 3; i++) {
		[sheet addAction:[UIAlertAction actionWithTitle:[self hb_vibrateName:i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
			[HBConfig setConfigValue:@(i) forKey:@"BackVibrate"];
			// 选完立即试一下手感；关闭档不震动
			if (i > 0) {
				NSInteger dur[] = { 0, 12, 25, 45 };
				NSDictionary *vib = @{ @"VibePattern": @[ @YES, @(dur[i]), @NO, @(dur[i]) ],
				                       @"Intensity": @(i == 1 ? 0.35 : (i == 2 ? 0.7 : 1.0)) };
				AudioServicesPlaySystemSoundWithVibration(4095, nil, vib);
			}
			[weakSelf hb_rebuild];
		}]];
	}
	[sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	if (sheet.popoverPresentationController) {
		sheet.popoverPresentationController.sourceView = self.view;
		sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
	}
	[self presentViewController:sheet animated:YES completion:nil];
}

- (void)hb_selectGlobalMode:(id)sender {
	UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"返回模式" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
	__weak typeof(self) weakSelf = self;
	[sheet addAction:[UIAlertAction actionWithTitle:HBStringFromGlobalMode(HBGlobalModeGeneric) style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
		[HBConfig setConfigValue:@(HBGlobalModeGeneric) forKey:@"GlobalMode"];
		[weakSelf hb_rebuild];
	}]];
	[sheet addAction:[UIAlertAction actionWithTitle:HBStringFromGlobalMode(HBGlobalModeProfilesOnly) style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
		[HBConfig setConfigValue:@(HBGlobalModeProfilesOnly) forKey:@"GlobalMode"];
		[weakSelf hb_rebuild];
	}]];
	[sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	if (sheet.popoverPresentationController) {
		sheet.popoverPresentationController.sourceView = self.view;
		sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
	}
	[self presentViewController:sheet animated:YES completion:nil];
}

- (void)hb_selectDetectMode:(id)sender {
	UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Home 键识别模式"
	                                                              message:@"自动识别：探测机械 Home 键，有则短按=返回，无则碰环=返回。改完请重启 SpringBoard。"
	                                                       preferredStyle:UIAlertControllerStyleActionSheet];
	__weak typeof(self) weakSelf = self;
	NSArray *titles = @[ @"自动识别（推荐）", @"强制机械按压", @"强制碰环轻触" ];
	for (NSInteger i = 0; i < 3; i++) {
		[sheet addAction:[UIAlertAction actionWithTitle:titles[i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
			[HBConfig setConfigValue:@(i) forKey:@"DetectMode"];
			[weakSelf hb_rebuild];
		}]];
	}
	[sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	if (sheet.popoverPresentationController) {
		sheet.popoverPresentationController.sourceView = self.view;
		sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
	}
	[self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - 操作

- (void)hb_rebuild {
	[HBUIHelper reloadController:self rebuild:^{
		_specifiers = [[self hb_buildSpecifiers] mutableCopy];
	}];
}

- (void)hb_manualAdd:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"添加 Bundle ID"
	                                                              message:@"输入要单独配置的 App Bundle ID（例如 com.tencent.xin）"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
		tf.placeholder = @"com.example.app";
		tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
		tf.autocorrectionType = UITextAutocorrectionTypeNo;
	}];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	[alert addAction:[UIAlertAction actionWithTitle:@"添加" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
		NSString *bid = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		if (!bid.length || ![bid containsString:@"."]) return;
		[HBConfig setProfile:[HBConfig mutableProfileForBundle:bid] forBundle:bid];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)hb_showText:(NSString *)title message:(NSString *)message {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)hb_sendFeedback:(id)sender {
	NSString *rootless = [[NSFileManager defaultManager] fileExistsAtPath:@"/var/jb"] ? @"rootless / roothide" : @"rootful";
	NSString *body = [NSString stringWithFormat:@"机型：%@\niOS：%@\n越狱环境：%@\n\n问题描述：\n复现步骤：\n\n（建议附上「分享诊断报告」导出的文本）",
	                  UIDevice.currentDevice.model, UIDevice.currentDevice.systemVersion, rootless];
	NSString *subject = [@"HomeBackRing 反馈" stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
	NSString *encodedBody = [body stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
	NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"mailto:3449919932@qq.com?subject=%@&body=%@", subject ?: @"", encodedBody ?: @""]];
	if ([[UIApplication sharedApplication] canOpenURL:url]) {
		[[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
	}
}

- (void)hb_shareDiagnostics:(id)sender {
	NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"HomeBackRing-诊断报告.txt"];
	NSError *error = nil;
	[[HBDiagnostics reportText] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&error];
	if (error) { [self hb_showText:@"导出失败" message:error.localizedDescription]; return; }
	UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
	if (activity.popoverPresentationController) {
		activity.popoverPresentationController.sourceView = self.view;
		activity.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
	}
	[self presentViewController:activity animated:YES completion:nil];
}

- (void)hb_clearDiagnostics:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空诊断记录" message:@"会删除事件与日志，不影响设置。" preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	[alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [HBDiagnostics clear]; }]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)hb_importExport:(id)sender {
	Class cls = NSClassFromString(@"HBImportExportController");
	if (cls) [self.navigationController pushViewController:[[cls alloc] init] animated:YES];
}

- (void)hb_resetAll:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复默认设置" message:@"会清空所有 App 配置与页面规则，返回默认行为。" preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	__weak typeof(self) weakSelf = self;
	[alert addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
		[HBConfig resetAll];
		[weakSelf hb_rebuild];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)hb_respring:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"重启 SpringBoard" message:@"屏幕会短暂黑屏，确定现在重启？" preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	[alert addAction:[UIAlertAction actionWithTitle:@"重启" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
		// 先发 Darwin 通知让 SpringBoard 自己退出（最可靠），再 killall 兜底
		CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
		                                     CFSTR("com.dafeiyu.homebackring.respring"), NULL, NULL, true);
		char *argv[] = { (char *)"killall", (char *)"-9", (char *)"SpringBoard", NULL };
		const char *paths[] = { "/usr/bin/killall", "/var/jb/usr/bin/killall", "/bin/killall", NULL };
		pid_t pid = 0;
		for (int i = 0; paths[i]; i++) {
			if (posix_spawn(&pid, paths[i], NULL, NULL, argv, environ) == 0) break;
		}
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

@end
