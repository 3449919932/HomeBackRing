// HomeBackRing 4.0.22.4 — 适配器运行状态（最近碰环事件）
#import "HBAdapterStatusController.h"
#import "HBConfig.h"
#import "HBAppScanner.h"
#import "HBUIHelper.h"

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

static NSString *HBEventString(id value) {
	return [value isKindOfClass:[NSString class]] ? value : @"-";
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

	NSArray *rawEvents = [HBDiagnostics recentEvents];
	NSMutableArray *events = [NSMutableArray array];
	for (id event in rawEvents) {
		if ([event isKindOfClass:[NSDictionary class]]) [events addObject:event];
	}
	NSArray *display = [[events reverseObjectEnumerator] allObjects];
	NSUInteger total = display.count;
	if (!display.count) {
		PSSpecifier *empty = [PSSpecifier preferenceSpecifierNamed:@"（暂无记录）" target:self set:NULL get:NULL detail:nil cell:PSTitleValueCell edit:nil];
		[empty setProperty:@"碰环一次后刷新" forKey:@"value"];
		[specs addObject:empty];
	}
	for (NSUInteger i = 0; i < display.count; i++) {
		NSDictionary *ev = display[i];
		NSString *bid = HBEventString(ev[@"b"]);
		NSString *name = [[HBAppScanner sharedScanner] displayNameForBundleId:bid];
		NSString *time = HBEventString(ev[@"t"]);
		NSString *label = [NSString stringWithFormat:@"%@  %@", time, name];
		if (![[name lowercaseString] isEqualToString:[bid lowercaseString]]) {
			label = [NSString stringWithFormat:@"%@  %@ (%@)", time, name, bid];
		}
		NSString *value = [NSString stringWithFormat:@"%@ → %@", HBEventString(ev[@"m"]), HBEventString(ev[@"r"])];
		PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:label target:self set:NULL get:NULL detail:nil cell:PSTitleValueCell edit:nil];
		[row setProperty:value forKey:@"value"];
		// 列表倒序显示，这里保存原数组下标供左滑删除使用。
		[row setProperty:@(total - 1 - i) forKey:@"hbEventIndex"];
		[specs addObject:row];
	}

	PSSpecifier *refresh = [PSSpecifier preferenceSpecifierNamed:@"刷新" target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	refresh->action = @selector(hb_refresh:);
	refresh.buttonAction = @selector(hb_refresh:);
	[specs addObject:refresh];

	PSSpecifier *clear = [PSSpecifier preferenceSpecifierNamed:@"清空碰环记录" target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	clear->action = @selector(hb_clearEvents:);
	clear.buttonAction = @selector(hb_clearEvents:);
	[specs addObject:clear];

	PSSpecifier *footer = [PSSpecifier groupSpecifierWithName:@""];
	[footer setProperty:@"左滑单条记录可删除；「清空碰环记录」会删除全部记录（不影响诊断日志）。如果清除时仍然闪退，请在自检页导出异常报告。" forKey:@"footerText"];
	[specs addObject:footer];
	return specs;
}

- (void)hb_refresh:(id)sender {
	[self hb_rebuild];
}

- (void)hb_rebuild {
	[HBUIHelper reloadController:self rebuild:^{
		_specifiers = [[self hb_buildSpecifiers] mutableCopy];
	}];
}

#pragma mark - 删除记录

- (void)hb_clearEvents:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空碰环记录"
	                                                              message:@"会删除全部最近碰环记录，诊断日志保留。确定清空？"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	__weak typeof(self) weakSelf = self;
	[alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
		[HBDiagnostics clearEvents];
		[weakSelf hb_rebuild];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (PSSpecifier *)hb_safeSpecifierAtIndexPath:(NSIndexPath *)indexPath {
	@try {
		return [self specifierAtIndexPath:indexPath];
	} @catch (NSException *exception) {
		[HBUIHelper logException:exception context:@"HBAdapterStatus specifierAtIndexPath"];
		return nil;
	}
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
	PSSpecifier *spec = [self hb_safeSpecifierAtIndexPath:indexPath];
	return [spec propertyForKey:@"hbEventIndex"] ? UITableViewCellEditingStyleDelete : UITableViewCellEditingStyleNone;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
	if (editingStyle != UITableViewCellEditingStyleDelete) return;
	PSSpecifier *spec = [self hb_safeSpecifierAtIndexPath:indexPath];
	NSNumber *index = [spec propertyForKey:@"hbEventIndex"];
	if (!index) return;
	[HBDiagnostics removeEventAtIndex:[index unsignedIntegerValue]];
	// 不能在 commitEditingStyle 里同步 reload：.tableView 正在处理删除动画。
	[self hb_rebuild];
}

@end
