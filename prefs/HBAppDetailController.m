// HomeBackRing 4.0 — 单个 App 配置
#import "HBAppDetailController.h"
#import "HBPageRulesController.h"
#import "HBConfig.h"
#import "HBAppScanner.h"
#import "HBChoiceController.h"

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
	PSSpecifier *bidRow = [PSSpecifier preferenceSpecifierNamed:@"Bundle ID" target:self
	                                                       set:NULL get:@selector(hb_valueBundleId:)
	                                                    detail:nil cell:PSTitleValueCell edit:nil];
	[bidRow setProperty:bid forKey:@"value"];
	[specs addObject:bidRow];

	PSSpecifier *effective = [PSSpecifier preferenceSpecifierNamed:@"当前生效模式" target:self
	                                                           set:NULL get:@selector(hb_valueEffectiveMode:)
	                                                        detail:nil cell:PSTitleValueCell edit:nil];
	[effective setProperty:HBStringFromAppMode([[HBConfig sharedConfig] effectiveModeForBundle:bid]) forKey:@"value"];
	[specs addObject:effective];

	PSSpecifier *modeGroup = [PSSpecifier groupSpecifierWithName:@"返回方式"];
	[modeGroup setProperty:@"跟随全局最省心；某个 App 误触发时改成“仅原生”；不想让它响应可改成“禁用”。" forKey:@"footerText"];
	[specs addObject:modeGroup];

	PSSpecifier *mode = [PSSpecifier preferenceSpecifierNamed:@"返回策略" target:self
	                                                       set:NULL get:@selector(hb_valueModeTitle:)
	                                                    detail:[HBChoiceController class]
	                                                      cell:PSLinkCell edit:nil];
	[mode setProperty:bid forKey:@"hbBundleId"];
	[specs addObject:mode];

	PSSpecifier *adGroup = [PSSpecifier groupSpecifierWithName:@"广告处理"];
	[adGroup setProperty:@"只影响碰环触发的开屏广告跳过；视频、网页、登录页不会被处理。打开后此 App 不再跳过广告。" forKey:@"footerText"];
	[specs addObject:adGroup];
	PSSpecifier *adOff = [PSSpecifier preferenceSpecifierNamed:@"此 App 关闭广告跳过" target:self
	                                                     set:@selector(hb_setAdSkipOff:forSpecifier:)
	                                                     get:@selector(hb_getAdSkipOff:)
	                                                  detail:nil cell:PSSwitchCell edit:nil];
	[specs addObject:adOff];

	// 特殊适配（小黑屋）：仅对需要专属逻辑的 App 显示。关掉后该 App 退回通用返回链。
	BOOL isSpecial = HBIsSpecialAppBundle(bid);
	if (isSpecial) {
		PSSpecifier *spGroup = [PSSpecifier groupSpecifierWithName:@"特殊适配"];
		[spGroup setProperty:@"该 App 有专属返回逻辑（看图/评论/分栏）。关闭后退回通用返回链，可用于排查问题。" forKey:@"footerText"];
		[specs addObject:spGroup];
		PSSpecifier *spRow = [PSSpecifier preferenceSpecifierNamed:@"启用特殊适配" target:self
		                                                     set:@selector(hb_setSpecial:forSpecifier:)
		                                                     get:@selector(hb_getSpecial:)
		                                                  detail:nil cell:PSSwitchCell edit:nil];
		[specs addObject:spRow];
	}

	PSSpecifier *moreGroup = [PSSpecifier groupSpecifierWithName:@"更多"];
	[specs addObject:moreGroup];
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

	PSSpecifier *resetRow = [PSSpecifier preferenceSpecifierNamed:@"重置此 App 配置" target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	resetRow->action = @selector(hb_resetApp:);
	resetRow.buttonAction = @selector(hb_resetApp:);
	[specs addObject:resetRow];
	return specs;
}

#pragma mark - getter / setter

- (id)hb_valueBundleId:(PSSpecifier *)spec {
	return [self hb_bundleId] ?: @"-";
}

- (id)hb_valueEffectiveMode:(PSSpecifier *)spec {
	return HBStringFromAppMode([[HBConfig sharedConfig] effectiveModeForBundle:[self hb_bundleId]]);
}

- (id)hb_valueModeTitle:(PSSpecifier *)spec {
	NSMutableDictionary *p = [self hb_profile];
	NSNumber *m = p[@"Mode"];
	NSInteger mode = m ? [m integerValue] : (NSInteger)HBAppModeInherit;
	NSArray *titles = @[ @"跟随全局", @"通用", @"仅原生", @"安全停止", @"禁用" ];
	return (mode >= 0 && mode < (NSInteger)titles.count) ? titles[mode] : @"跟随全局";
}

- (id)hb_valueNative:(PSSpecifier *)spec {
	return @"收键盘 → pop 导航栈";
}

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

- (id)hb_getSpecial:(PSSpecifier *)spec {
	NSDictionary *p = [self hb_profile];
	id v = p[@"Special"];
	return @(v ? [v boolValue] : YES); // 默认开启，保持现有行为
}

- (void)hb_setSpecial:(id)value forSpecifier:(PSSpecifier *)spec {
	NSMutableDictionary *p = [self hb_profile];
	p[@"Special"] = @([value boolValue]);
	[HBConfig setProfile:p forBundle:[self hb_bundleId]];
	[self hb_rebuild];
}

- (id)hb_getAdSkipOff:(PSSpecifier *)spec {
	return @([self.hb_profile[@"AdSkipOff"] boolValue]);
}

- (void)hb_setAdSkipOff:(id)value forSpecifier:(PSSpecifier *)spec {
	NSMutableDictionary *p = [self hb_profile];
	p[@"AdSkipOff"] = @([value boolValue]);
	[HBConfig setProfile:p forBundle:[self hb_bundleId]];
	[self hb_rebuild];
}

#pragma mark - 操作

- (void)hb_resetApp:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"重置此 App"
	                                                              message:@"会删除该 App 的模式与页面规则，恢复为跟随全局。"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	__weak typeof(self) weakSelf = self;
	[alert addAction:[UIAlertAction actionWithTitle:@"重置" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
		NSString *bid = [weakSelf hb_bundleId];
		[HBConfig removeProfileForBundle:bid];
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
