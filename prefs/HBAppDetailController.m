// HomeBackRing 4.0 — 单个 App 配置
#import "HBAppDetailController.h"
#import "HBPageRulesController.h"
#import "HBConfig.h"
#import "HBAppScanner.h"

@interface HBAppDetailController ()
@property (nonatomic, copy) NSString *resolvedBundleId;
@end

@implementation HBAppDetailController

- (NSString *)hb_bundleId {
	if (self.resolvedBundleId.length) return self.resolvedBundleId;
	NSString *bid = [self.specifier propertyForKey:@"hbBundleId"];
	self.resolvedBundleId = bid ?: @"";
	return self.resolvedBundleId;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	NSString *name = [self.specifier propertyForKey:@"hbAppName"];
	if (!name.length) name = [[HBAppScanner sharedScanner] displayNameForBundleId:[self hb_bundleId]];
	self.title = name.length ? name : [self hb_bundleId];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	if (!self.title.length) {
		NSString *name = [self.specifier propertyForKey:@"hbAppName"];
		if (!name.length) name = [[HBAppScanner sharedScanner] displayNameForBundleId:[self hb_bundleId]];
		self.title = name.length ? name : [self hb_bundleId];
	}
	[self hb_rebuildNow];
}

- (id)specifiers {
	if (_specifiers == nil) {
		_specifiers = [[self hb_buildSpecifiers] mutableCopy];
	}
	return _specifiers;
}

- (NSMutableDictionary *)hb_profile {
	return [HBConfig mutableProfileForBundle:[self hb_bundleId]];
}

- (NSArray *)hb_adaptersFromProfile:(NSDictionary *)profile {
	id list = profile[@"Adapters"];
	if ([list isKindOfClass:[NSArray class]]) return list;
	return HBAllAdapters();
}

- (NSArray *)hb_buildSpecifiers {
	NSString *bid = [self hb_bundleId];
	NSMutableArray *specs = [NSMutableArray array];

	PSSpecifier *info = [PSSpecifier groupSpecifierWithName:@"应用信息"];
	[specs addObject:info];
	PSSpecifier *bidRow = [PSSpecifier preferenceSpecifierNamed:@"Bundle ID" target:self set:NULL get:NULL detail:nil cell:PSTitleValueCell edit:nil];
	[bidRow setProperty:bid forKey:@"value"];
	[specs addObject:bidRow];

	PSSpecifier *effective = [PSSpecifier preferenceSpecifierNamed:@"当前有效模式" target:self set:NULL get:NULL detail:nil cell:PSTitleValueCell edit:nil];
	[effective setProperty:HBStringFromAppMode([[HBConfig sharedConfig] effectiveModeForBundle:bid]) forKey:@"value"];
	[specs addObject:effective];

	PSSpecifier *modeGroup = [PSSpecifier groupSpecifierWithName:@"返回模式"];
	[modeGroup setProperty:@"“跟随全局”＝用设置首页的全局模式。“仅原生”只收键盘 + pop 导航栈，不做看图/按钮启发式。“安全停止”什么都不做，适合容易误触的 App。“禁用”等同拉黑。" forKey:@"footerText"];
	[specs addObject:modeGroup];

	PSSpecifier *mode = [PSSpecifier preferenceSpecifierNamed:@"返回策略" target:self
	                                                        set:@selector(hb_setMode:forSpecifier:)
	                                                        get:@selector(hb_getMode:)
	                                                     detail:nil cell:PSLinkListCell edit:nil];
	[mode setProperty:@[ @(HBAppModeInherit), @(HBAppModeGeneric), @(HBAppModeNativeOnly), @(HBAppModeSafeStop), @(HBAppModeDisabled) ]
	            forKey:@"validValues"];
	[mode setProperty:@[ @"跟随全局", @"通用（3.19）", @"仅原生", @"安全停止", @"禁用" ]
	            forKey:@"titles"];
	[mode setProperty:@[ @"跟随全局", @"通用（3.19）", @"仅原生", @"安全停止", @"禁用" ]
	            forKey:@"validTitles"];
	[mode setProperty:@(HBAppModeInherit) forKey:@"default"];
	[specs addObject:mode];

	PSSpecifier *adapterGroup = [PSSpecifier groupSpecifierWithName:@"适配器开关"];
	[adapterGroup setProperty:@"默认全开＝3.19 顺序：关模态导航 → 全屏看图 tap → 顶部返回按钮。关掉某项可定位误触，但会降低通用性。专用适配器（微信/酷安/抖音）在 4.1 接入，当前不影响行为。" forKey:@"footerText"];
	[specs addObject:adapterGroup];

	PSSpecifier *nativeRow = [PSSpecifier preferenceSpecifierNamed:@"原生返回（内置）" target:self set:NULL get:NULL detail:nil cell:PSTitleValueCell edit:nil];
	[nativeRow setProperty:@"收键盘 → pop 导航栈" forKey:@"value"];
	[specs addObject:nativeRow];

	NSArray *switches = @[
		@[ @"模态导航 dismiss", HBAdapterModal ],
		@[ @"全屏看图 tap", HBAdapterImageTap ],
		@[ @"顶部返回按钮", HBAdapterTopBarBack ],
	];
	for (NSArray *item in switches) {
		PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:item[0] target:self
		                                                      set:@selector(hb_setAdapter:forSpecifier:)
		                                                      get:@selector(hb_getAdapter:)
		                                                   detail:nil cell:PSSwitchCell edit:nil];
		[row setProperty:item[1] forKey:@"hbAdapter"];
		[specs addObject:row];
	}

	NSArray *reserved = @[ @"微信朋友圈看图", @"微信聊天", @"酷安看图", @"抖音评论区" ];
	for (NSString *title in reserved) {
		PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:title target:self set:NULL get:NULL detail:nil cell:PSTitleValueCell edit:nil];
		[row setProperty:@"4.1 适配器（未启用）" forKey:@"value"];
		[specs addObject:row];
	}

	NSMutableDictionary *profile = [self hb_profile];
	NSArray *rules = profile[@"PageRules"];
	PSSpecifier *rulesRow = [PSSpecifier preferenceSpecifierNamed:[NSString stringWithFormat:@"页面级规则（%lu）", (unsigned long)rules.count]
	                                                       target:self set:NULL get:NULL
	                                                       detail:[HBPageRulesController class]
	                                                         cell:PSLinkCell edit:nil];
	[rulesRow setProperty:bid forKey:@"hbBundleId"];
	NSString *name = [self.specifier propertyForKey:@"hbAppName"];
	if (name.length) [rulesRow setProperty:name forKey:@"hbAppName"];
	[specs addObject:rulesRow];

	PSSpecifier *blacklistGroup = [PSSpecifier groupSpecifierWithName:@"黑名单"];
	PSSpecifier *blacklistSwitch = [PSSpecifier preferenceSpecifierNamed:@"完全禁用（加入黑名单）" target:self
	                                                              set:@selector(hb_setBlacklisted:forSpecifier:)
	                                                              get:@selector(hb_getBlacklisted:)
	                                                           detail:nil cell:PSSwitchCell edit:nil];
	[specs addObject:blacklistGroup];
	[specs addObject:blacklistSwitch];

	PSSpecifier *dangerGroup = [PSSpecifier groupSpecifierWithName:@"操作"];
	PSSpecifier *resetRow = [PSSpecifier preferenceSpecifierNamed:@"重置此 App 配置" target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	resetRow->action = @selector(hb_resetApp:);
	resetRow.buttonAction = @selector(hb_resetApp:);
	[specs addObject:dangerGroup];
	[specs addObject:resetRow];
	return specs;
}

#pragma mark - getter / setter

- (id)hb_getMode:(PSSpecifier *)spec {
	NSMutableDictionary *p = [self hb_profile];
	return p[@"Mode"] ?: @(HBAppModeInherit);
}

- (void)hb_setMode:(id)value forSpecifier:(PSSpecifier *)spec {
	NSMutableDictionary *p = [self hb_profile];
	p[@"Mode"] = @([value integerValue]);
	[HBConfig setProfile:p forBundle:[self hb_bundleId]];
	[self hb_rebuild];
}

- (id)hb_getAdapter:(PSSpecifier *)spec {
	NSString *adapter = [spec propertyForKey:@"hbAdapter"];
	NSArray *adapters = [self hb_adaptersFromProfile:[self hb_profile]];
	return @([adapters containsObject:adapter]);
}

- (void)hb_setAdapter:(id)value forSpecifier:(PSSpecifier *)spec {
	NSString *adapter = [spec propertyForKey:@"hbAdapter"];
	NSMutableDictionary *p = [self hb_profile];
	NSMutableArray *adapters = [NSMutableArray arrayWithArray:[self hb_adaptersFromProfile:p]];
	if ([value boolValue]) {
		if (![adapters containsObject:adapter]) [adapters addObject:adapter];
	} else {
		[adapters removeObject:adapter];
	}
	p[@"Adapters"] = adapters.copy;
	[HBConfig setProfile:p forBundle:[self hb_bundleId]];
	[self hb_rebuild];
}

- (id)hb_getBlacklisted:(PSSpecifier *)spec {
	return @([[HBConfig sharedConfig] isBlacklisted:[self hb_bundleId]]);
}

- (void)hb_setBlacklisted:(id)value forSpecifier:(PSSpecifier *)spec {
	NSMutableArray *list = [NSMutableArray arrayWithArray:[[HBConfig sharedConfig] blacklist]];
	NSString *bid = [self hb_bundleId];
	if ([value boolValue]) {
		if (![list containsObject:bid]) [list addObject:bid];
	} else {
		[list removeObject:bid];
	}
	[HBConfig setBlacklist:list.copy];
	[self hb_rebuild];
}

#pragma mark - 操作

- (void)hb_resetApp:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"重置此 App"
	                                                              message:@"会删除该 App 的模式、页面规则与黑名单标记，恢复为跟随全局。"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	__weak typeof(self) weakSelf = self;
	[alert addAction:[UIAlertAction actionWithTitle:@"重置" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
		NSString *bid = [weakSelf hb_bundleId];
		[HBConfig removeProfileForBundle:bid];
		NSMutableArray *list = [NSMutableArray arrayWithArray:[[HBConfig sharedConfig] blacklist]];
		[list removeObject:bid];
		[HBConfig setBlacklist:list.copy];
		[weakSelf hb_rebuild];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)hb_rebuild {
	// cell 的 setter 里同步重建 table 容易重入，推迟到下一个 runloop
	dispatch_async(dispatch_get_main_queue(), ^{
		[self hb_rebuildNow];
	});
}

- (void)hb_rebuildNow {
	if (!self.isViewLoaded) return;
	_specifiers = [[self hb_buildSpecifiers] mutableCopy];
	[self reload];
}

@end
