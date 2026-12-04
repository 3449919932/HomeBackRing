// HomeBackRing 4.0.22.5 — 广告跳过独立设置模块
#import "HBAdSkipController.h"
#import "HBConfig.h"
#import "HBUIHelper.h"
#import <objc/message.h>

@implementation HBAdSkipController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"广告跳过";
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

- (NSArray *)hb_buildSpecifiers {
	NSMutableArray *specs = [NSMutableArray array];

	PSSpecifier *intro = [PSSpecifier groupSpecifierWithName:@"独立模块"];
	[intro setProperty:@"广告跳过与碰环返回互不干扰。碰环时优先识别广告；只有命中下方已开启的场景才会点击跳过。" forKey:@"footerText"];
	[specs addObject:intro];

	PSSpecifier *master = [PSSpecifier preferenceSpecifierNamed:@"启用广告跳过" target:self
	                                                      set:@selector(hb_setMaster:forSpecifier:)
	                                                      get:@selector(hb_getMaster:)
	                                                   detail:nil cell:PSSwitchCell edit:nil];
	[specs addObject:master];

	PSSpecifier *sceneGroup = [PSSpecifier groupSpecifierWithName:@"广告场景与应对方法"];
	[sceneGroup setProperty:@"低风险默认开启；高风险默认关闭。每个场景都列出识别依据与处理方式，按实际误触情况调整。" forKey:@"footerText"];
	[specs addObject:sceneGroup];

	for (NSDictionary *item in HBAdScenarioDescriptions()) {
		NSString *key = item[@"key"];
		NSString *title = item[@"title"];
		if (![key isKindOfClass:[NSString class]] || ![title isKindOfClass:[NSString class]]) continue;
		PSSpecifier *group = [PSSpecifier groupSpecifierWithName:title];
		NSString *footer = [NSString stringWithFormat:@"识别：%@\n方法：%@\n误触风险：%@（默认%@）",
		                    item[@"detect"] ?: @"-", item[@"method"] ?: @"-", item[@"risk"] ?: @"-",
		                    [item[@"default"] boolValue] ? @"开启" : @"关闭"];
		[group setProperty:footer forKey:@"footerText"];
		[specs addObject:group];

		PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:[NSString stringWithFormat:@"处理「%@」", title]
		                                                 target:self
		                                                    set:@selector(hb_setScenario:forSpecifier:)
		                                                    get:@selector(hb_getScenario:)
		                                                 detail:nil cell:PSSwitchCell edit:nil];
		[row setProperty:key forKey:@"hbAdKey"];
		[specs addObject:row];
	}

	PSSpecifier *more = [PSSpecifier groupSpecifierWithName:@"更多"];
	[more setProperty:@"开启诊断模式后，命中记录会写入「碰环 / 广告记录」。" forKey:@"footerText"];
	[specs addObject:more];

	PSSpecifier *apps = [PSSpecifier preferenceSpecifierNamed:@"按 App 单独关闭 / 开启" target:self set:NULL get:NULL
	                                                   detail:nil cell:PSButtonCell edit:nil];
	apps->action = @selector(hb_openAppList:);
	apps.buttonAction = @selector(hb_openAppList:);
	[specs addObject:apps];

	PSSpecifier *records = [PSSpecifier preferenceSpecifierNamed:@"查看命中记录" target:self set:NULL get:NULL
	                                                      detail:nil cell:PSButtonCell edit:nil];
	records->action = @selector(hb_openRecords:);
	records.buttonAction = @selector(hb_openRecords:);
	[specs addObject:records];

	PSSpecifier *reset = [PSSpecifier preferenceSpecifierNamed:@"恢复默认场景" target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	reset->action = @selector(hb_resetScenarios:);
	reset.buttonAction = @selector(hb_resetScenarios:);
	[specs addObject:reset];

	PSSpecifier *help = [PSSpecifier preferenceSpecifierNamed:@"识别原理与限制…" target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	help->action = @selector(hb_showHelp:);
	help.buttonAction = @selector(hb_showHelp:);
	[specs addObject:help];
	return specs;
}

#pragma mark - getter / setter

- (id)hb_getMaster:(PSSpecifier *)spec {
	return @([[HBConfig configValueForKey:@"AdsSkip"] boolValue]);
}

- (void)hb_setMaster:(id)value forSpecifier:(PSSpecifier *)spec {
	[HBConfig setConfigValue:@([value boolValue]) forKey:@"AdsSkip"];
}

- (id)hb_getScenario:(PSSpecifier *)spec {
	NSString *key = [spec propertyForKey:@"hbAdKey"];
	return @([HBConfig adScenarioEnabled:key]);
}

- (void)hb_setScenario:(id)value forSpecifier:(PSSpecifier *)spec {
	NSString *key = [spec propertyForKey:@"hbAdKey"];
	[HBConfig setAdScenario:key enabled:[value boolValue]];
	[self hb_rebuild];
}

#pragma mark - 操作

- (void)hb_rebuild {
	[HBUIHelper reloadController:self rebuild:^{
		_specifiers = [[self hb_buildSpecifiers] mutableCopy];
	}];
}

- (void)hb_pushClass:(Class)cls {
	if (!cls) return;
	UIViewController *vc = [[cls alloc] init];
	if ([self respondsToSelector:@selector(pushController:animate:)]) {
		((void (*)(id, SEL, id, BOOL))objc_msgSend)(self, @selector(pushController:animate:), vc, YES);
	} else if (self.navigationController) {
		[self.navigationController pushViewController:vc animated:YES];
	}
}

- (void)hb_openAppList:(id)sender {
	[self hb_pushClass:NSClassFromString(@"HBAppListController")];
}

- (void)hb_openRecords:(id)sender {
	[self hb_pushClass:NSClassFromString(@"HBAdapterStatusController")];
}

- (void)hb_resetScenarios:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复默认场景"
	                                                              message:@"开屏 / 插屏 / Endcard 开启，信息流 / 激励 / 视频贴片 / 网页广告关闭。确定恢复？"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	__weak typeof(self) weakSelf = self;
	[alert addAction:[UIAlertAction actionWithTitle:@"恢复" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
		[HBConfig resetAdScenarios];
		[weakSelf hb_rebuild];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)hb_showHelp:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"识别原理与限制"
	                                                              message:@"插件不关闭广告控制器，只点击明确可识别的跳过 / 关闭控件：\n1. 类名或 superview 命中广告容器（Splash、LaunchScreen、广告 SDK 视图）；\n2. 「跳过」文字带倒计时数字（如 跳过 5s）；\n3. Endcard 的「关闭广告 / 进入应用」。\n\n登录、授权、支付、看图浮层永不处理；信息流、激励视频、视频贴片、网页广告默认关闭，避免误点或影响奖励。\n\n注意：部分 App 会给跳过按钮加约 0.5 秒延迟，越狱插件只能点得比手指快，无法提前到广告出现之前。"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
	[self presentViewController:alert animated:YES completion:nil];
}

@end
