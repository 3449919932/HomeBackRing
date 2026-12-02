// HomeBackRing 4.0 — 页面级规则（按 pageKey 覆盖返回模式）
#import "HBPageRulesController.h"
#import "HBConfig.h"

@implementation HBPageRulesController

- (NSString *)hb_bundleId {
	NSString *bid = [self.specifier propertyForKey:@"hbBundleId"];
	return bid ?: @"";
}

- (NSArray *)hb_rules {
	NSMutableDictionary *p = [HBConfig mutableProfileForBundle:[self hb_bundleId]];
	id rules = p[@"PageRules"];
	return [rules isKindOfClass:[NSArray class]] ? rules : @[];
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

- (NSString *)hb_modeTitle:(HBAppMode)mode {
	switch (mode) {
		case HBAppModeInherit: return @"跟随 App";
		case HBAppModeGeneric: return @"通用（3.19）";
		case HBAppModeNativeOnly: return @"仅原生";
		case HBAppModeSafeStop: return @"安全停止";
		case HBAppModeDisabled: return @"禁用";
	}
	return @"通用（3.19）";
}

- (NSArray *)hb_buildSpecifiers {
	NSMutableArray *specs = [NSMutableArray array];
	PSSpecifier *group = [PSSpecifier groupSpecifierWithName:@"页面级规则"];
	[group setProperty:@"pageKey 由「顶层控制器 | 导航容器 | presented | keyWindow」的类名拼成，规则做大小写不敏感子串匹配。例：微信朋友圈看图匹配 WCImageFullScreen；通用看图匹配 PhotoBrowser。开启诊断模式后，可在“适配器运行状态”看到实际 pageKey。" forKey:@"footerText"];
	[specs addObject:group];

	NSArray *rules = [self hb_rules];
	NSInteger index = 0;
	for (NSDictionary *rule in rules) {
		NSString *match = rule[@"Match"];
		HBAppMode mode = (HBAppMode)[rule[@"Mode"] integerValue];
		NSString *label = [NSString stringWithFormat:@"“%@” → %@", match ?: @"?", [self hb_modeTitle:mode]];
		PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:label target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
		row->action = @selector(hb_editRule:);
	row.buttonAction = @selector(hb_editRule:);
		[row setProperty:@(index) forKey:@"hbRuleIndex"];
		[specs addObject:row];
		index++;
	}

	PSSpecifier *add = [PSSpecifier preferenceSpecifierNamed:@"添加页面规则…" target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	add->action = @selector(hb_addRule:);
	add.buttonAction = @selector(hb_addRule:);
	[specs addObject:add];

	PSSpecifier *footer = [PSSpecifier groupSpecifierWithName:@""];
	[footer setProperty:@"页面规则只影响匹配到的页面，其他页面仍用 App 的返回策略。左滑可删除规则。" forKey:@"footerText"];
	[specs addObject:footer];
	return specs;
}

#pragma mark - 编辑

- (void)hb_addRule:(id)sender {
	[self hb_promptMatch:nil index:-1];
}

- (void)hb_editRule:(id)sender {
	PSSpecifier *spec = [sender isKindOfClass:[PSSpecifier class]] ? sender : [sender specifier];
	NSNumber *idx = [spec propertyForKey:@"hbRuleIndex"];
	if (!idx) return;
	NSInteger index = idx.integerValue;
	NSArray *rules = [self hb_rules];
	if (index < 0 || index >= (NSInteger)rules.count) return;
	NSDictionary *rule = rules[index];
	[self hb_promptMatch:rule[@"Match"] index:index];
}

- (void)hb_promptMatch:(NSString *)existing index:(NSInteger)index {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:(index >= 0 ? @"编辑页面规则" : @"添加页面规则")
	                                                              message:@"输入页面类名关键字（子串匹配）"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
		tf.text = existing;
		tf.placeholder = @"例如 WCImageFullScreen";
		tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
		tf.autocorrectionType = UITextAutocorrectionTypeNo;
	}];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	__weak typeof(self) weakSelf = self;
	[alert addAction:[UIAlertAction actionWithTitle:@"下一步" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
		NSString *match = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		if (!match.length) return;
		[weakSelf hb_presentModePickerForMatch:match index:index];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)hb_presentModePickerForMatch:(NSString *)match index:(NSInteger)index {
	UIAlertController *sheet = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"“%@”的返回策略", match]
	                                                               message:nil
	                                                        preferredStyle:UIAlertControllerStyleActionSheet];
	NSArray *modes = @[ @(HBAppModeGeneric), @(HBAppModeNativeOnly), @(HBAppModeSafeStop), @(HBAppModeDisabled) ];
	__weak typeof(self) weakSelf = self;
	for (NSNumber *num in modes) {
		HBAppMode mode = (HBAppMode)num.integerValue;
		[sheet addAction:[UIAlertAction actionWithTitle:[weakSelf hb_modeTitle:mode] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
			[weakSelf hb_saveRule:match mode:mode index:index];
		}]];
	}
	[sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	if (sheet.popoverPresentationController) {
		sheet.popoverPresentationController.sourceView = self.view;
		sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
	}
	[self presentViewController:sheet animated:YES completion:nil];
}

- (void)hb_saveRule:(NSString *)match mode:(HBAppMode)mode index:(NSInteger)index {
	NSMutableDictionary *p = [HBConfig mutableProfileForBundle:[self hb_bundleId]];
	NSMutableArray *rules = [NSMutableArray arrayWithArray:p[@"PageRules"] ?: @[]];
	NSDictionary *rule = @{ @"Match": match, @"Mode": @(mode) };
	if (index >= 0 && index < (NSInteger)rules.count) rules[index] = rule;
	else [rules addObject:rule];
	p[@"PageRules"] = rules.copy;
	[HBConfig setProfile:p forBundle:[self hb_bundleId]];
	[self hb_rebuild];
}

#pragma mark - 删除

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
	PSSpecifier *spec = [self specifierAtIndexPath:indexPath];
	return [spec propertyForKey:@"hbRuleIndex"] != nil;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
	if (editingStyle != UITableViewCellEditingStyleDelete) return;
	PSSpecifier *spec = [self specifierAtIndexPath:indexPath];
	NSNumber *idx = [spec propertyForKey:@"hbRuleIndex"];
	if (!idx) return;
	NSMutableDictionary *p = [HBConfig mutableProfileForBundle:[self hb_bundleId]];
	NSMutableArray *rules = [NSMutableArray arrayWithArray:p[@"PageRules"] ?: @[]];
	if (idx.integerValue < (NSInteger)rules.count) [rules removeObjectAtIndex:idx.integerValue];
	p[@"PageRules"] = rules.copy;
	[HBConfig setProfile:p forBundle:[self hb_bundleId]];
	[self hb_rebuild];
}

- (void)hb_rebuild {
	_specifiers = [[self hb_buildSpecifiers] mutableCopy];
	[self reload];
}

@end
