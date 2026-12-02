// HomeBackRing 4.0 — 适配器运行状态（最近碰环事件）
#import "HBAdapterStatusController.h"
#import "HBConfig.h"
#import "HBAppScanner.h"

@implementation HBAdapterStatusController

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

	PSSpecifier *group = [PSSpecifier groupSpecifierWithName:@"最近碰环"];
	if (![[HBConfig sharedConfig] diagnosticsEnabled]) {
		[group setProperty:@"诊断模式未开启：这里只显示历史记录。打开设置首页的“诊断模式（只观察）”后，每次碰环会记录匹配结果。" forKey:@"footerText"];
	} else {
		[group setProperty:@"记录只包含：时间、Bundle ID、pageKey、模式、最终执行到哪一步。诊断模式不会执行额外动作。" forKey:@"footerText"];
	}
	[specs addObject:group];

	NSArray *events = [[HBDiagnostics recentEvents] reverseObjectEnumerator].allObjects;
	if (!events.count) {
		PSSpecifier *empty = [PSSpecifier preferenceSpecifierNamed:@"（暂无记录）" target:self set:NULL get:NULL detail:nil cell:PSTitleValueCell edit:nil];
		[empty setProperty:@"碰环一次后刷新" forKey:@"value"];
		[specs addObject:empty];
	}
	for (NSDictionary *ev in events) {
		NSString *bid = ev[@"b"] ?: @"?";
		NSString *name = [[HBAppScanner sharedScanner] displayNameForBundleId:bid];
		NSString *time = ev[@"t"] ?: @"-";
		NSString *label = [NSString stringWithFormat:@"%@  %@", time, name];
		NSString *value = [NSString stringWithFormat:@"%@ → %@", ev[@"m"] ?: @"?", ev[@"r"] ?: @"-"];
		PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:label target:self set:NULL get:NULL detail:nil cell:PSTitleValueCell edit:nil];
		[row setProperty:value forKey:@"value"];
		[specs addObject:row];
	}

	PSSpecifier *refresh = [PSSpecifier preferenceSpecifierNamed:@"刷新" target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	refresh->action = @selector(hb_refresh:);
	refresh.buttonAction = @selector(hb_refresh:);
	[specs addObject:refresh];

	PSSpecifier *footer = [PSSpecifier groupSpecifierWithName:@""];
	[footer setProperty:@"pageKey 形如「顶层控制器|导航容器|presented|keyWindow」。专用适配器（微信/酷安/抖音）4.1 接入后，这里会显示具体命中的适配器名。" forKey:@"footerText"];
	[specs addObject:footer];
	return specs;
}

- (void)hb_refresh:(id)sender {
	[self hb_rebuild];
}

- (void)hb_rebuild {
	_specifiers = [[self hb_buildSpecifiers] mutableCopy];
	[self reload];
}

@end
