// HomeBackRing 4.0 — 已安装 App 列表（自动发现）
#import "HBAppListController.h"
#import "HBAppDetailController.h"
#import "HBAppScanner.h"
#import "HBConfig.h"

@interface HBAppListController ()
@property (nonatomic, copy) NSString *filterText;
@property (nonatomic) BOOL showSystemApps;
@end

@implementation HBAppListController

- (id)specifiers {
	if (_specifiers == nil) {
		_specifiers = [[self hb_buildSpecifiers] mutableCopy];
	}
	return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	_specifiers = [[self hb_buildSpecifiers] mutableCopy];
	[self reload];
}

- (NSArray *)hb_buildSpecifiers {
	NSMutableArray *specs = [NSMutableArray array];

	PSSpecifier *intro = [PSSpecifier groupSpecifierWithName:@"App 适配（自动发现）"];
	[intro setProperty:@"配置按 Bundle ID 保存。未配置的 App 沿用全局策略；默认“通用”＝3.19 行为，不会因为新增设置而失效。" forKey:@"footerText"];
	[specs addObject:intro];

	NSString *searchLabel = self.filterText.length ? [NSString stringWithFormat:@"搜索：%@（点按修改）", self.filterText] : @"搜索 App…（名称 / Bundle ID）";
	PSSpecifier *search = [PSSpecifier preferenceSpecifierNamed:searchLabel target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	search->action = @selector(searchApps:);
	search.buttonAction = @selector(searchApps:);
	[specs addObject:search];

	PSSpecifier *toggle = [PSSpecifier preferenceSpecifierNamed:(self.showSystemApps ? @"隐藏系统 App" : @"显示系统 App") target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	toggle->action = @selector(toggleSystemApps:);
	toggle.buttonAction = @selector(toggleSystemApps:);
	[specs addObject:toggle];

	NSArray *all = [[HBAppScanner sharedScanner] allApps];
	NSString *filter = self.filterText;
	NSMutableArray *userApps = [NSMutableArray array];
	NSMutableArray *systemApps = [NSMutableArray array];
	for (HBAppRecord *rec in all) {
		if (filter.length) {
			NSRange r1 = [rec.name rangeOfString:filter options:NSCaseInsensitiveSearch];
			NSRange r2 = [rec.bundleId rangeOfString:filter options:NSCaseInsensitiveSearch];
			if (r1.location == NSNotFound && r2.location == NSNotFound) continue;
		}
		if ([rec.type isEqualToString:@"User"]) [userApps addObject:rec];
		else [systemApps addObject:rec];
	}

	[specs addObject:[self hb_groupForTitle:[NSString stringWithFormat:@"用户 App（%lu）", (unsigned long)userApps.count]]];
	for (HBAppRecord *rec in userApps) [specs addObject:[self hb_rowForRecord:rec]];

	if (self.showSystemApps) {
		[specs addObject:[self hb_groupForTitle:[NSString stringWithFormat:@"系统 App（%lu）", (unsigned long)systemApps.count]]];
		for (HBAppRecord *rec in systemApps) [specs addObject:[self hb_rowForRecord:rec]];
	}

	PSSpecifier *footer = [PSSpecifier groupSpecifierWithName:@""];
	[footer setProperty:@"点进任意 App 可设置：返回模式、页面级规则、适配器开关、黑名单。系统 App 默认只走“收键盘 + 导航栈 pop”。" forKey:@"footerText"];
	[specs addObject:footer];
	return specs;
}

- (PSSpecifier *)hb_groupForTitle:(NSString *)title {
	PSSpecifier *group = [PSSpecifier groupSpecifierWithName:title];
	return group;
}

- (PSSpecifier *)hb_rowForRecord:(HBAppRecord *)rec {
	NSDictionary *profile = [[HBConfig sharedConfig] profileForBundle:rec.bundleId];
	NSString *suffix = @"";
	if ([[HBConfig sharedConfig] isBlacklisted:rec.bundleId]) suffix = @"  · 黑名单";
	else if (profile) suffix = @"  · 已配置";
	PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:[rec.name stringByAppendingString:suffix]
	                                                  target:self set:NULL get:NULL
	                                                  detail:[HBAppDetailController class]
	                                                    cell:PSLinkCell edit:nil];
	[row setProperty:rec.bundleId forKey:@"hbBundleId"];
	[row setProperty:rec.name forKey:@"hbAppName"];
	return row;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = [super tableView:tableView cellForRowAtIndexPath:indexPath];
	PSSpecifier *spec = [self specifierAtIndexPath:indexPath];
	NSString *bid = [spec propertyForKey:@"hbBundleId"];
	if (bid.length && [cell isKindOfClass:[PSTableCell class]]) {
		UIImage *icon = [[HBAppScanner sharedScanner] iconForBundleId:bid];
		if (icon) ((PSTableCell *)cell).icon = icon;
	}
	return cell;
}

#pragma mark - 操作

- (void)searchApps:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"搜索 App"
	                                                              message:@"按名称或 Bundle ID 过滤"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
		tf.text = self.filterText;
		tf.placeholder = @"微信 / com.tencent.xin";
		tf.clearButtonMode = UITextFieldViewModeWhileEditing;
	}];
	[alert addAction:[UIAlertAction actionWithTitle:@"清除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
		self.filterText = nil;
		[self hb_reload];
	}]];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	__weak typeof(self) weakSelf = self;
	[alert addAction:[UIAlertAction actionWithTitle:@"搜索" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
		weakSelf.filterText = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		[weakSelf hb_reload];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)toggleSystemApps:(id)sender {
	self.showSystemApps = !self.showSystemApps;
	[self hb_reload];
}

- (void)hb_reload {
	_specifiers = [[self hb_buildSpecifiers] mutableCopy];
	[self reload];
}

@end
