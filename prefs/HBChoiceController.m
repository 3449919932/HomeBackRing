#import "HBChoiceController.h"
#import "HBConfig.h"
#import <Preferences/PSSpecifier.h>

@interface HBChoiceController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy) NSString *bundleId;
@property (nonatomic, copy) NSArray<NSString *> *titles;
@property (nonatomic, assign) NSInteger currentMode;
@end

@implementation HBChoiceController

- (NSString *)hb_bundleId {
	if (self.bundleId.length) return self.bundleId;
	NSString *bid = [self.specifier propertyForKey:@"hbBundleId"];
	self.bundleId = bid ?: @"";
	return self.bundleId;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"返回策略";
	self.titles = @[ @"跟随全局", @"通用", @"仅原生", @"安全停止", @"禁用" ];
	NSDictionary *p = [HBConfig mutableProfileForBundle:[self hb_bundleId]];
	NSNumber *m = p[@"Mode"];
	self.currentMode = m ? [m integerValue] : (NSInteger)HBAppModeInherit;

	self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
	self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	self.tableView.dataSource = self;
	self.tableView.delegate = self;
	[self.view addSubview:self.tableView];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return (NSInteger)self.titles.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"HBModeCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:ident];
	cell.textLabel.text = self.titles[indexPath.row];
	cell.detailTextLabel.text = (indexPath.row == 4) ? @"仅对被管理的 App 生效" : nil;
	cell.accessoryType = (indexPath.row == self.currentMode) ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	self.currentMode = indexPath.row;
	NSMutableDictionary *p = [HBConfig mutableProfileForBundle:[self hb_bundleId]];
	p[@"Mode"] = @(self.currentMode);
	[HBConfig setProfile:p forBundle:[self hb_bundleId]];
	[tableView reloadData];
	[self.navigationController popViewControllerAnimated:YES];
}

@end
