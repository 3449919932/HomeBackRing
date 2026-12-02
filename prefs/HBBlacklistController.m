// HomeBackRing 4.0 — 黑名单
#import "HBBlacklistController.h"
#import "HBAppDetailController.h"
#import "HBAppScanner.h"
#import "HBConfig.h"

@implementation HBBlacklistController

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
	PSSpecifier *group = [PSSpecifier groupSpecifierWithName:@"黑名单"];
	[group setProperty:@"黑名单里的 App 碰环完全不动作（等同于“禁用”），优先级高于页面规则。左滑可移除。" forKey:@"footerText"];
	[specs addObject:group];

	NSArray *list = [[HBConfig sharedConfig] blacklist];
	for (NSString *bid in list) {
		NSString *name = [[HBAppScanner sharedScanner] displayNameForBundleId:bid];
		PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:[NSString stringWithFormat:@"%@（%@）", name, bid]
		                                                  target:self set:NULL get:NULL
		                                                  detail:[HBAppDetailController class]
		                                                    cell:PSLinkCell edit:nil];
		[row setProperty:bid forKey:@"hbBundleId"];
		[row setProperty:name forKey:@"hbAppName"];
		[specs addObject:row];
	}

	PSSpecifier *add = [PSSpecifier preferenceSpecifierNamed:@"添加 Bundle ID 到黑名单…" target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	add->action = @selector(hb_addBlacklist:);
	add.buttonAction = @selector(hb_addBlacklist:);
	[specs addObject:add];

	PSSpecifier *footer = [PSSpecifier groupSpecifierWithName:@""];
	[footer setProperty:[NSString stringWithFormat:@"当前共 %lu 个。点进 App 可关闭“完全禁用”开关移出黑名单。", (unsigned long)list.count] forKey:@"footerText"];
	[specs addObject:footer];
	return specs;
}

- (void)hb_addBlacklist:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"加入黑名单"
	                                                              message:@"输入 Bundle ID"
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
		if (!bid.length) return;
		NSMutableArray *list = [NSMutableArray arrayWithArray:[[HBConfig sharedConfig] blacklist]];
		if (![list containsObject:bid]) [list addObject:bid];
		[HBConfig setBlacklist:list.copy];
		[weakSelf hb_rebuild];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
	PSSpecifier *spec = [self specifierAtIndexPath:indexPath];
	return [spec propertyForKey:@"hbBundleId"] != nil;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
	if (editingStyle != UITableViewCellEditingStyleDelete) return;
	PSSpecifier *spec = [self specifierAtIndexPath:indexPath];
	NSString *bid = [spec propertyForKey:@"hbBundleId"];
	if (!bid.length) return;
	NSMutableArray *list = [NSMutableArray arrayWithArray:[[HBConfig sharedConfig] blacklist]];
	[list removeObject:bid];
	[HBConfig setBlacklist:list.copy];
	[self hb_rebuild];
}

- (void)hb_rebuild {
	_specifiers = [[self hb_buildSpecifiers] mutableCopy];
	[self reload];
}

@end
