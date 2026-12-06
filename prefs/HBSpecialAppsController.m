// HomeBackRing 4.0.23.49 — 内置特殊适配 App 清单（二级页面）
#import "HBSpecialAppsController.h"
#import "HBConfig.h"
#import "HBAppDetailController.h"
#import "HBAppScanner.h"
#import "HBUIHelper.h"
#import <objc/message.h>

@interface HBSpecialAppsController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<NSDictionary *> *profiles;
@end

@implementation HBSpecialAppsController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"特殊适配 App";
	self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
	self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
	self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	self.tableView.dataSource = self;
	self.tableView.delegate = self;
	[self.view addSubview:self.tableView];

	UILabel *footer = [[UILabel alloc] initWithFrame:CGRectMake(20, 0, self.view.bounds.size.width - 40, 66)];
	footer.numberOfLines = 0;
	footer.font = [UIFont systemFontOfSize:12];
	footer.textColor = [UIColor secondaryLabelColor];
	footer.text = @"这些 App 内置了专属返回逻辑（看图、视频、评论面板、键盘两步返回）。关闭开关后该 App 退回通用返回链，便于排查误触发。";
	self.tableView.tableFooterView = footer;
	self.profiles = HBSpecialAppProfiles();
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	self.profiles = HBSpecialAppProfiles();
	[self.tableView reloadData];
}

#pragma mark - 数据

- (BOOL)hb_specialOnForBundle:(NSString *)bid {
	NSDictionary *p = [[HBConfig sharedConfig] profileForBundle:bid];
	id v = p[@"Special"];
	return v ? [v boolValue] : YES;
}

- (void)hb_switchChanged:(UISwitch *)sender {
	NSDictionary *item = self.profiles[sender.tag];
	NSString *bid = item[@"bid"];
	if (!bid.length) return;
	NSMutableDictionary *p = [HBConfig mutableProfileForBundle:bid];
	p[@"Special"] = @(sender.isOn);
	[HBConfig setProfile:p forBundle:bid];
}

#pragma mark - UITableViewDataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return self.profiles.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	return [NSString stringWithFormat:@"内置特殊适配（%lu）", (unsigned long)self.profiles.count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *const identifier = @"HBSpecialAppCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
	if (!cell) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
	}
	NSDictionary *item = self.profiles[indexPath.row];
	NSString *bid = item[@"bid"] ?: @"";
	NSString *name = item[@"name"] ?: bid;
	BOOL on = [self hb_specialOnForBundle:bid];

	cell.textLabel.text = [NSString stringWithFormat:@"%@%@", name, on ? @"" : @"  · 已关闭"];
	cell.detailTextLabel.text = [NSString stringWithFormat:@"%@\n%@", bid, item[@"detail"] ?: @""];
	cell.detailTextLabel.numberOfLines = 2;
	cell.imageView.image = [HBUIHelper hb_safeIconForBundleId:bid];
	cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;

	UISwitch *sw = [[UISwitch alloc] init];
	sw.on = on;
	sw.tag = indexPath.row;
	[sw addTarget:self action:@selector(hb_switchChanged:) forControlEvents:UIControlEventValueChanged];
	cell.accessoryView = sw;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	NSDictionary *item = self.profiles[indexPath.row];
	NSString *bid = item[@"bid"] ?: @"";
	NSString *name = item[@"name"] ?: bid;
	PSSpecifier *spec = [PSSpecifier preferenceSpecifierNamed:name target:nil set:NULL get:NULL detail:nil cell:PSLinkCell edit:nil];
	[spec setProperty:bid forKey:@"hbBundleId"];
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

@end
