// HomeBackRing 4.0.22.5 — 已安装 App 列表（自绘表格，避免 PSListController 刷新冲突）
#import "HBAppListController.h"
#import "HBAppDetailController.h"
#import "HBSpecialAppsController.h"
#import "HBAppScanner.h"
#import "HBConfig.h"
#import "HBUIHelper.h"
#import <objc/message.h>

@interface HBAppListController ()
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UIButton *systemToggle;
@property (nonatomic, strong) NSArray<HBAppRecord *> *userApps;
@property (nonatomic, strong) NSArray<HBAppRecord *> *sideloadApps;
@property (nonatomic, strong) NSArray<HBAppRecord *> *systemApps;
@property (nonatomic, copy) NSString *filterText;
@property (nonatomic) BOOL showSystemApps;
@property (nonatomic) NSUInteger reloadToken;
@end

@implementation HBAppListController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"App 适配";
	self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

	self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
	self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	self.tableView.dataSource = self;
	self.tableView.delegate = self;
	[self.view addSubview:self.tableView];

	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 92)];
	UISearchBar *bar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, header.bounds.size.width, 44)];
	bar.placeholder = @"搜索 App 名称或 Bundle ID";
	bar.autocapitalizationType = UITextAutocapitalizationTypeNone;
	bar.autocorrectionType = UITextAutocorrectionTypeNo;
	bar.returnKeyType = UIReturnKeyDone;
	bar.delegate = self;
	self.searchBar = bar;
	[header addSubview:bar];

	UIButton *toggle = [UIButton buttonWithType:UIButtonTypeSystem];
	toggle.frame = CGRectMake(12, 50, header.bounds.size.width - 24, 34);
	toggle.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
	[toggle addTarget:self action:@selector(toggleSystemApps:) forControlEvents:UIControlEventTouchUpInside];
	self.systemToggle = toggle;
	[header addSubview:toggle];

	self.tableView.tableHeaderView = header;
	[self hb_reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self hb_reloadData];
}

#pragma mark - 数据

- (void)hb_reloadData {
	NSArray *all = [[HBAppScanner sharedScanner] allApps];
	NSMutableArray *users = [NSMutableArray array];
	NSMutableArray *sideload = [NSMutableArray array];
	NSMutableArray *system = [NSMutableArray array];
	NSString *filter = self.filterText;
	for (id obj in all) {
		if (![obj isKindOfClass:[HBAppRecord class]]) continue;
		HBAppRecord *rec = obj;
		NSString *name = [rec.name isKindOfClass:[NSString class]] ? rec.name : @"";
		NSString *bid = [rec.bundleId isKindOfClass:[NSString class]] ? rec.bundleId : @"";
		if (filter.length) {
			NSRange r1 = [name rangeOfString:filter options:NSCaseInsensitiveSearch];
			NSRange r2 = [bid rangeOfString:filter options:NSCaseInsensitiveSearch];
			if (r1.location == NSNotFound && r2.location == NSNotFound) continue;
		}
		if ([rec.type isEqualToString:@"User"]) [users addObject:rec];
		else if ([rec.type isEqualToString:@"Sideload"]) [sideload addObject:rec];
		else [system addObject:rec];
	}
	self.userApps = users.copy;
	self.sideloadApps = sideload.copy;
	self.systemApps = system.copy;
	[self.systemToggle setTitle:(self.showSystemApps ? @"隐藏系统 App" : @"显示系统 App") forState:UIControlStateNormal];
	[self.tableView reloadData];
}

- (NSArray<HBAppRecord *> *)hb_recordsForSection:(NSInteger)section {
	if (section == 0) return @[]; // 快捷入口
	if (section == 1) return self.userApps;
	if (section == 2) return self.sideloadApps;
	return self.systemApps;
}

#pragma mark - UITableViewDataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	return self.showSystemApps ? 4 : 3;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	if (section == 0) return 1;
	NSArray *records = [self hb_recordsForSection:section];
	return records.count ?: 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	if (section == 0) return @"快捷入口";
	NSUInteger count = [self hb_recordsForSection:section].count;
	if (section == 1) return [NSString stringWithFormat:@"用户 App（%lu）", (unsigned long)count];
	if (section == 2) return [NSString stringWithFormat:@"侧载 / 巨魔 App（%lu）", (unsigned long)count];
	return [NSString stringWithFormat:@"系统 App（%lu）", (unsigned long)count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *const identifier = @"HBAppListCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
	if (!cell) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
	}
	if (indexPath.section == 0) {
		cell.textLabel.text = @"特殊适配 App";
		cell.detailTextLabel.text = [NSString stringWithFormat:@"查看 %lu 个内置专属适配的应用与开关",
		                             (unsigned long)HBSpecialAppProfiles().count];
		cell.imageView.image = nil;
		cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
		return cell;
	}
	NSArray *records = [self hb_recordsForSection:indexPath.section];
	if (!records.count) {
		cell.textLabel.text = @"（无匹配 App）";
		cell.detailTextLabel.text = nil;
		cell.imageView.image = nil;
		cell.accessoryType = UITableViewCellAccessoryNone;
		return cell;
	}
	HBAppRecord *rec = records[indexPath.row];
	NSString *name = [rec.name isKindOfClass:[NSString class]] ? rec.name : (rec.bundleId ?: @"未知");
	NSDictionary *profile = [[HBConfig sharedConfig] profileForBundle:rec.bundleId];
	cell.textLabel.text = profile ? [name stringByAppendingString:@"  · 已配置"] : name;
	cell.detailTextLabel.text = rec.bundleId;
	cell.imageView.image = [HBUIHelper hb_safeIconForBundleId:rec.bundleId];
	cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	if (indexPath.section == 0) {
		HBSpecialAppsController *vc = [[HBSpecialAppsController alloc] init];
		if ([self respondsToSelector:@selector(pushController:animate:)]) {
			((void (*)(id, SEL, id, BOOL))objc_msgSend)(self, @selector(pushController:animate:), vc, YES);
		} else if (self.navigationController) {
			[self.navigationController pushViewController:vc animated:YES];
		} else {
			[self presentViewController:vc animated:YES completion:nil];
		}
		return;
	}
	NSArray *records = [self hb_recordsForSection:indexPath.section];
	if (indexPath.row >= (NSInteger)records.count) return;
	HBAppRecord *rec = records[indexPath.row];
	NSString *name = [rec.name isKindOfClass:[NSString class]] ? rec.name : (rec.bundleId ?: @"未知");
	PSSpecifier *spec = [PSSpecifier preferenceSpecifierNamed:name target:nil set:NULL get:NULL detail:nil cell:PSLinkCell edit:nil];
	[spec setProperty:rec.bundleId forKey:@"hbBundleId"];
	[spec setProperty:name forKey:@"hbAppName"];
	HBAppDetailController *detail = [[HBAppDetailController alloc] init];
	detail.specifier = spec;
	if ([self respondsToSelector:@selector(pushController:animate:)]) {
		((void (*)(id, SEL, id, BOOL))objc_msgSend)(self, @selector(pushController:animate:), detail, YES);
	} else if (self.navigationController) {
		[self.navigationController pushViewController:detail animated:YES];
	} else {
		[self presentViewController:detail animated:YES completion:nil];
	}
}

#pragma mark - 搜索

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
	NSString *t = [searchText ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	NSString *newFilter = t.length ? t : nil;
	if (self.filterText.length == 0 && newFilter.length == 0) return;
	self.filterText = newFilter;
	NSUInteger token = ++self.reloadToken;
	__weak typeof(self) weakSelf = self;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		if (token == weakSelf.reloadToken && weakSelf.isViewLoaded) [weakSelf hb_reloadData];
	});
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
	[searchBar resignFirstResponder];
	self.filterText = searchBar.text.length ? searchBar.text : nil;
	[self hb_reloadData];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
	[self.searchBar resignFirstResponder];
}

- (void)toggleSystemApps:(id)sender {
	self.showSystemApps = !self.showSystemApps;
	self.reloadToken++;
	[self hb_reloadData];
}

@end
