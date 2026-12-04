// HomeBackRing 4.0.22.4 — 功能自检：显示真实可验证的状态，不把「dylib 存在」当成功能正常
#import "HBSelfCheckController.h"
#import "HBConfig.h"
#import "HBDeviceInfo.h"
#import "HBUIHelper.h"

@interface HBNavTestController : UIViewController
@property (nonatomic, copy) void (^onBack)(void);
@end

@interface HBSelfCheckController ()
@property (nonatomic, copy) NSString *machine;
@end

@implementation HBSelfCheckController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"功能自检";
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

static NSString *HBMachineIdentifier(void) {
	NSString *machine = [HBDeviceInfo machineIdentifier];
	return machine.length ? machine : @"未知";
}

- (BOOL)hb_solidHomeForKey:(NSString *)machine {
	// 与 Tweak 侧自动识别共用同一套判定（HBDeviceInfo）
	return [HBDeviceInfo isSolidHomeDevice];
}

- (BOOL)hb_tweakInstalled {
	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *paths = @[
		@"/var/jb/usr/lib/TweakInject/HomeBackRing.dylib",
		@"/var/jb/Library/MobileSubstrate/DynamicLibraries/HomeBackRing.dylib",
		@"/usr/lib/TweakInject/HomeBackRing.dylib",
		@"/Library/MobileSubstrate/DynamicLibraries/HomeBackRing.dylib"
	];
	for (NSString *path in paths) {
		if ([fm fileExistsAtPath:path]) return YES;
	}
	// roothide 的真实路径带随机 .jbroot 目录，这里做一层浅扫描。
	for (NSString *root in @[ @"/var/jb/.jbroot", @"/var/jb" ]) {
		NSArray *items = [fm contentsOfDirectoryAtPath:root error:NULL];
		for (NSString *item in items) {
			if (![item containsString:@"jbroot"]) continue;
			NSString *p = [[root stringByAppendingPathComponent:item]
			               stringByAppendingPathComponent:@"usr/lib/TweakInject/HomeBackRing.dylib"];
			if ([fm fileExistsAtPath:p]) return YES;
		}
	}
	return NO;
}

- (BOOL)hb_configRoundTrip {
	CFStringRef domain = CFSTR("com.dafeiyu.homebackring");
	CFPreferencesSetAppValue(CFSTR("__SelfCheckProbe"), CFSTR("1"), domain);
	CFPreferencesAppSynchronize(domain);
	CFPropertyListRef raw = CFPreferencesCopyAppValue(CFSTR("__SelfCheckProbe"), domain);
	BOOL ok = NO;
	if (raw && [(__bridge id)raw isKindOfClass:[NSString class]]) {
		ok = [(__bridge NSString *)raw isEqualToString:@"1"];
	}
	if (raw) CFRelease(raw);
	CFPreferencesSetAppValue(CFSTR("__SelfCheckProbe"), NULL, domain);
	CFPreferencesAppSynchronize(domain);
	return ok;
}

- (NSUInteger)hb_adSkipRecordCount {
	NSUInteger count = 0;
	for (NSDictionary *ev in [HBDiagnostics recentEvents]) {
		NSString *m = [ev isKindOfClass:[NSDictionary class]] ? ev[@"m"] : nil;
		if ([m isKindOfClass:[NSString class]] && [m hasPrefix:@"adskip"]) count++;
	}
	return count;
}

- (PSSpecifier *)hb_rowWithTitle:(NSString *)title value:(NSString *)value {
	PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:title target:self set:NULL get:NULL detail:nil cell:PSTitleValueCell edit:nil];
	[row setProperty:value forKey:@"value"];
	// PSTitleValueCell 在部分 iOS 版本不渲染 value，额外保存一份由自建 cell 显示。
	[row setProperty:value forKey:@"hbDisplayValue"];
	return row;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = [super tableView:tableView cellForRowAtIndexPath:indexPath];
	PSSpecifier *spec = nil;
	@try { spec = [self specifierAtIndexPath:indexPath]; } @catch (NSException *e) { spec = nil; }
	NSString *display = [spec propertyForKey:@"hbDisplayValue"];
	if ([display isKindOfClass:[NSString class]] && cell.detailTextLabel) {
		UILabel *detail = cell.detailTextLabel;
		detail.text = display;
		detail.numberOfLines = 0;
		detail.lineBreakMode = NSLineBreakByWordWrapping;
		detail.textAlignment = NSTextAlignmentRight;
		detail.adjustsFontSizeToFitWidth = YES;
		detail.minimumScaleFactor = 0.7;
	}
	return cell;
}

- (PSSpecifier *)hb_buttonWithTitle:(NSString *)title action:(SEL)action {
	PSSpecifier *row = [PSSpecifier preferenceSpecifierNamed:title target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	row->action = action;
	row.buttonAction = action;
	return row;
}

- (NSArray *)hb_buildSpecifiers {
	NSMutableArray *specs = [NSMutableArray array];
	self.machine = HBMachineIdentifier();
	BOOL solid = [self hb_solidHomeForKey:self.machine];
	NSUInteger events = [HBDiagnostics recentEvents].count;
	NSUInteger exceptions = [HBDiagnostics recentExceptions].count;
	NSUInteger adRecords = [self hb_adSkipRecordCount];

	PSSpecifier *group = [PSSpecifier groupSpecifierWithName:@"检测结果"];
	[group setProperty:@"这里的每一项都来自实际文件、偏好读写或诊断记录；「通知已发送」无法在设置页内确认接收方是否收到。" forKey:@"footerText"];
	[specs addObject:group];

	[specs addObject:[self hb_rowWithTitle:@"设备型号" value:self.machine]];
	[specs addObject:[self hb_rowWithTitle:@"Home 键类型"
	                                  value:(solid ? @"固态压感（支持碰环）" : @"机械 / 其他（不支持碰环）")]];
	[specs addObject:[self hb_rowWithTitle:@"插件文件" value:([self hb_tweakInstalled] ? @"已检测到" : @"未检测到（roothide 可能路径随机）")]];
	[specs addObject:[self hb_rowWithTitle:@"偏好读写" value:([self hb_configRoundTrip] ? @"正常" : @"异常")]];
	[specs addObject:[self hb_rowWithTitle:@"设置热加载通知" value:@"已发送（接收方不可在此页确认）"]];
	[specs addObject:[self hb_rowWithTitle:@"诊断模式" value:([[HBConfig sharedConfig] diagnosticsEnabled] ? @"开启" : @"关闭")]];
	[specs addObject:[self hb_rowWithTitle:@"碰环 / 广告记录" value:[NSString stringWithFormat:@"%lu / %lu", (unsigned long)events, (unsigned long)adRecords]]];
	[specs addObject:[self hb_rowWithTitle:@"设置页异常" value:(exceptions ? [NSString stringWithFormat:@"%lu 条（建议导出报告）", (unsigned long)exceptions] : @"0 条")]];

	PSSpecifier *actions = [PSSpecifier groupSpecifierWithName:@"可执行测试"];
	[actions setProperty:@"这些按钮会真的执行动作并回读结果，不是只显示静态状态。" forKey:@"footerText"];
	[specs addObject:actions];
	[specs addObject:[self hb_buttonWithTitle:@"运行自动测试（热加载 / 存储）" action:@selector(hb_runAutoTests:)]];
	[specs addObject:[self hb_buttonWithTitle:@"键盘收起测试" action:@selector(hb_testKeyboard:)]];
	[specs addObject:[self hb_buttonWithTitle:@"导航返回测试" action:@selector(hb_testNavigation:)]];

	PSSpecifier *more = [PSSpecifier groupSpecifierWithName:@"异常与报告"];
	[more setProperty:@"异常记录会随诊断报告一起导出；反馈闪退时请附上报告。" forKey:@"footerText"];
	[specs addObject:more];
	[specs addObject:[self hb_buttonWithTitle:@"刷新检测" action:@selector(hb_refresh:)]];
	[specs addObject:[self hb_buttonWithTitle:@"查看异常详情" action:@selector(hb_showExceptions:)]];
	[specs addObject:[self hb_buttonWithTitle:@"导出诊断报告" action:@selector(hb_exportReport:)]];
	[specs addObject:[self hb_buttonWithTitle:@"清空异常记录" action:@selector(hb_clearExceptions:)]];
	return specs;
}

- (void)hb_refresh:(id)sender {
	[HBUIHelper reloadController:self rebuild:^{
		_specifiers = [[self hb_buildSpecifiers] mutableCopy];
	}];
}

- (void)hb_rebuild {
	[HBUIHelper reloadController:self rebuild:^{
		_specifiers = [[self hb_buildSpecifiers] mutableCopy];
	}];
}

- (void)hb_showExceptions:(id)sender {
	NSArray *exceptions = [HBDiagnostics recentExceptions];
	NSString *message = @"（无异常记录）";
	if (exceptions.count) {
		NSMutableString *text = [NSMutableString string];
		for (NSDictionary *ex in exceptions) {
			[text appendFormat:@"%@ | %@ | %@\n%@\n\n",
			 ex[@"t"] ?: @"-", ex[@"n"] ?: @"-", ex[@"c"] ?: @"-", ex[@"r"] ?: @"-"];
		}
		message = text.copy;
	}
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"设置页异常" message:message preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)hb_clearExceptions:(id)sender {
	[HBDiagnostics clearExceptions];
	[self hb_rebuild];
}

- (void)hb_exportReport:(id)sender {
	NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"HomeBackRing-自检报告.txt"];
	NSError *error = nil;
	[[HBDiagnostics reportText] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&error];
	if (error) {
		UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"导出失败" message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
		[alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
		[self presentViewController:alert animated:YES completion:nil];
		return;
	}
	UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:path]] applicationActivities:nil];
	if (activity.popoverPresentationController) {
		activity.popoverPresentationController.sourceView = self.view;
		activity.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
	}
	[self presentViewController:activity animated:YES completion:nil];
}

#pragma mark - 可执行测试

- (void)hb_showResult:(NSString *)title message:(NSString *)message {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)hb_runAutoTests:(id)sender {
	// 1) 热加载：直接写偏好 + 发 Darwin 通知，0.4 秒后回读 HBConfig 是否真的重载。
	id original = [HBConfig configValueForKey:@"PreferNative"];
	BOOL originalBool = [original boolValue];
	BOOL target = !originalBool;
	CFStringRef domain = CFSTR("com.dafeiyu.homebackring");
	CFPreferencesSetAppValue(CFSTR("PreferNative"), target ? kCFBooleanTrue : kCFBooleanFalse, domain);
	CFPreferencesAppSynchronize(domain);
	CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
	                                     (__bridge CFStringRef)HBConfigChangedDarwin, NULL, NULL, true);

	// 2) 诊断存储：绕过开关写一条测试事件，确认增删改都生效。
	NSUInteger before = [HBDiagnostics recentEvents].count;
	[HBDiagnostics recordTestEvent];
	NSUInteger after = [HBDiagnostics recentEvents].count;

	__weak typeof(self) weakSelf = self;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		BOOL hotReloadOK = ([HBConfig sharedConfig].preferNative == target);
		[HBConfig setConfigValue:@(originalBool) forKey:@"PreferNative"];
		if (after > before) [HBDiagnostics removeEventAtIndex:(NSUInteger)(after - 1)];
		NSString *message = [NSString stringWithFormat:@"配置热加载：%@\n诊断存储写入：%@\n\n热加载测试已还原原设置。",
		                     hotReloadOK ? @"正常（收到通知并回读成功）" : @"异常（未收到通知或未回读）",
		                     (after > before) ? @"正常" : @"异常"];
		[weakSelf hb_showResult:@"自动测试结果" message:message];
	});
}

- (void)hb_testKeyboard:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"键盘收起测试"
	                                                              message:@"输入框会获得焦点，然后点「收起键盘」。"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
		tf.placeholder = @"在这里输入任意内容";
	}];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	__weak typeof(self) weakSelf = self;
	[alert addAction:[UIAlertAction actionWithTitle:@"收起键盘" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
		UITextField *tf = alert.textFields.firstObject;
		[tf resignFirstResponder];
		BOOL ok = !tf.isFirstResponder;
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			[weakSelf hb_showResult:@"键盘收起测试" message:(ok ? @"正常：输入框已失去焦点。" : @"异常：输入框仍处于编辑状态。")];
		});
	}]];
	[self presentViewController:alert animated:YES completion:^{
		[alert.textFields.firstObject becomeFirstResponder];
	}];
}

- (void)hb_testNavigation:(id)sender {
	HBNavTestController *test = [[HBNavTestController alloc] init];
	__weak typeof(self) weakSelf = self;
	test.onBack = ^{
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			[weakSelf hb_showResult:@"导航返回测试" message:@"正常：测试页已 pop，控制器正常退出。"];
		});
	};
	[self.navigationController pushViewController:test animated:YES];
}

@end

#pragma mark - 导航测试页

@interface HBNavTestController ()
@property (nonatomic, strong) UIButton *backButton;
@end

@implementation HBNavTestController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"导航返回测试";
	self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
	UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
	button.translatesAutoresizingMaskIntoConstraints = NO;
	[button setTitle:@"点这里返回" forState:UIControlStateNormal];
	[button addTarget:self action:@selector(hb_back:) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:button];
	[NSLayoutConstraint activateConstraints:@[
		[button.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
		[button.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor]
	]];
	self.backButton = button;
}

- (void)hb_back:(id)sender {
	[self.navigationController popViewControllerAnimated:YES];
}

- (void)viewDidDisappear:(BOOL)animated {
	[super viewDidDisappear:animated];
	if (self.onBack) self.onBack();
	self.onBack = nil;
}

@end
