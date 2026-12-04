// HomeBackRing 4.0 — 配置导入 / 导出
#import "HBImportExportController.h"
#import "HBConfig.h"

static NSString *const HBDefaultImportPath = @"/var/mobile/Library/HomeBackRing/import.plist";

@implementation HBImportExportController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"导入 / 导出";
}

- (id)specifiers {
	if (_specifiers == nil) {
		_specifiers = [[self hb_buildSpecifiers] mutableCopy];
	}
	return _specifiers;
}

- (NSArray *)hb_buildSpecifiers {
	NSMutableArray *specs = [NSMutableArray array];
	PSSpecifier *group = [PSSpecifier groupSpecifierWithName:@"配置文件"];
	[group setProperty:@"导出包含：启用、全局模式、原生优先、未知 App 策略、诊断开关、Apps（含页面规则）。导入只覆盖这些键，不动其他偏好。" forKey:@"footerText"];
	[specs addObject:group];

	PSSpecifier *exportCfg = [PSSpecifier preferenceSpecifierNamed:@"导出配置（.plist）" target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	exportCfg->action = @selector(hb_exportConfig:);
	exportCfg.buttonAction = @selector(hb_exportConfig:);
	[specs addObject:exportCfg];

	PSSpecifier *exportReport = [PSSpecifier preferenceSpecifierNamed:@"导出诊断报告（.txt）" target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	exportReport->action = @selector(hb_exportReport:);
	exportReport.buttonAction = @selector(hb_exportReport:);
	[specs addObject:exportReport];

	PSSpecifier *importGroup = [PSSpecifier groupSpecifierWithName:@"导入"];
	[importGroup setProperty:@"从“文件”选择 .plist，或用 Filza 把配置放到 /var/mobile/Library/HomeBackRing/import.plist 后点第二项。导入后立即热加载。" forKey:@"footerText"];
	[specs addObject:importGroup];

	PSSpecifier *importFile = [PSSpecifier preferenceSpecifierNamed:@"从文件导入…" target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	importFile->action = @selector(hb_importFromFile:);
	importFile.buttonAction = @selector(hb_importFromFile:);
	[specs addObject:importFile];

	PSSpecifier *importPath = [PSSpecifier preferenceSpecifierNamed:@"从默认路径导入" target:self set:NULL get:NULL detail:nil cell:PSButtonCell edit:nil];
	importPath->action = @selector(hb_importFromDefaultPath:);
	importPath.buttonAction = @selector(hb_importFromDefaultPath:);
	[specs addObject:importPath];

	PSSpecifier *footer = [PSSpecifier groupSpecifierWithName:@""];
	[footer setProperty:@"配置放在共享偏好域 com.dafeiyu.homebackring；导出文件可直接用文本编辑器修改后再导入。" forKey:@"footerText"];
	[specs addObject:footer];
	return specs;
}

#pragma mark - 导出

- (NSDictionary *)hb_currentConfig {
	NSMutableDictionary *config = [NSMutableDictionary dictionary];
	NSArray *keys = @[ @"Enabled", @"GlobalMode", @"PreferNative", @"UnknownPolicy",
	                   @"Diagnostics", @"Apps", @"AdScenarios", @"DetectMode" ];
	for (NSString *key in keys) {
		id value = [HBConfig configValueForKey:key];
		if (value) config[key] = value;
	}
	return config;
}

- (void)hb_exportConfig:(id)sender {
	NSDictionary *config = [self hb_currentConfig];
	NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"HomeBackRing-4.0-配置.plist"];
	if (![config writeToFile:path atomically:YES]) {
		[self hb_alert:@"导出失败" message:@"写入临时文件失败。"];
		return;
	}
	[self hb_shareFile:[NSURL fileURLWithPath:path]];
}

- (void)hb_exportReport:(id)sender {
	NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"HomeBackRing-4.0-诊断报告.txt"];
	NSError *err = nil;
	[[HBDiagnostics reportText] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&err];
	if (err) {
		[self hb_alert:@"导出失败" message:err.localizedDescription];
		return;
	}
	[self hb_shareFile:[NSURL fileURLWithPath:path]];
}

#pragma mark - 导入

- (void)hb_importFromFile:(id)sender {
	UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
	                                          initWithDocumentTypes:@[ @"com.apple.property-list", @"public.data" ]
	                                                          inMode:UIDocumentPickerModeImport];
	picker.delegate = self;
	picker.allowsMultipleSelection = NO;
	[self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
	NSURL *url = urls.firstObject;
	if (!url) return;
	BOOL scoped = [url startAccessingSecurityScopedResource];
	NSData *data = [NSData dataWithContentsOfURL:url];
	if (scoped) [url stopAccessingSecurityScopedResource];
	if (!data.length) {
		[self hb_alert:@"导入失败" message:@"读不到文件内容。"];
		return;
	}
	[self hb_applyData:data source:url.lastPathComponent];
}

- (void)hb_importFromDefaultPath:(id)sender {
	NSData *data = [NSData dataWithContentsOfFile:HBDefaultImportPath];
	if (!data.length) {
		[self hb_alert:@"找不到配置文件" message:[NSString stringWithFormat:@"请把文件放到：\n%@", HBDefaultImportPath]];
		return;
	}
	[self hb_applyData:data source:HBDefaultImportPath];
}

- (void)hb_applyData:(NSData *)data source:(NSString *)source {
	id plist = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
	if (![plist isKindOfClass:[NSDictionary class]]) {
		[self hb_alert:@"导入失败" message:@"文件不是有效的配置 plist。"];
		return;
	}
	NSDictionary *config = plist;
	NSArray *keys = @[ @"Enabled", @"GlobalMode", @"PreferNative", @"UnknownPolicy",
	                   @"Diagnostics", @"Apps", @"AdScenarios", @"DetectMode" ];
	NSInteger applied = 0;
	for (NSString *key in keys) {
		id value = config[key];
		if (!value) continue;
		if ([key isEqualToString:@"Apps"] && ![value isKindOfClass:[NSDictionary class]]) continue;
		if ([key isEqualToString:@"AdScenarios"] && ![value isKindOfClass:[NSDictionary class]]) continue;
		[HBConfig setConfigValue:value forKey:key];
		applied++;
	}
	[self hb_alert:(applied ? @"导入完成" : @"没有可导入的键")
	         message:[NSString stringWithFormat:@"来源：%@\n已应用 %ld 项。配置已热加载。", source, (long)applied]];
}

#pragma mark - 工具

- (void)hb_alert:(NSString *)title message:(NSString *)message {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)hb_shareFile:(NSURL *)url {
	UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
	if (activity.popoverPresentationController) {
		activity.popoverPresentationController.sourceView = self.view;
		activity.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
	}
	[self presentViewController:activity animated:YES completion:nil];
}

@end
