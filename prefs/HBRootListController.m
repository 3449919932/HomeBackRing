// HomeBackRing 4.0 — 设置首页（自绘，不依赖 PSSpecifier 渲染链）
#import "HBRootListController.h"
#import "HBImportExportController.h"
#import "HBConfig.h"
#import <spawn.h>
#import <unistd.h>

extern char **environ;

#include <signal.h>
#include <dlfcn.h>
#include <sys/sysctl.h>

static BOOL HBKillSpringBoardByPid(void) {
	typedef int (*ListFn)(uint32_t, uint32_t *, uint32_t);
	typedef int (*NameFn)(int, char *, uint32_t);
	void *h = dlopen("/usr/lib/libproc.dylib", RTLD_LAZY);
	if (!h) return NO;
	ListFn listpids = (ListFn)dlsym(h, "proc_listpids");
	NameFn nameproc = (NameFn)dlsym(h, "proc_name");
	if (!listpids || !nameproc) { dlclose(h); return NO; }
	uint32_t buf[4096];
	int n = listpids(1, buf, sizeof(buf));
	if (n <= 0) { dlclose(h); return NO; }
	int count = n / sizeof(uint32_t);
	BOOL ok = NO;
	for (int i = 0; i < count; i++) {
		char name[256] = {0};
		if (nameproc((int)buf[i], name, sizeof(name)) > 0 && strcmp(name, "SpringBoard") == 0) {
			if (kill((pid_t)buf[i], SIGKILL) == 0) ok = YES;
		}
	}
	dlclose(h);
	return ok;
}

static BOOL HBRespring(void) {
	CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
	                                     CFSTR("com.dafeiyu.homebackring.respring"), NULL, NULL, true);
	// 兜底：killall / kill pid（不一定成功，但不影响上面的 respring 通知）
	char *argv[] = { (char *)"killall", (char *)"-9", (char *)"SpringBoard", NULL };
	const char *paths[] = { "/usr/bin/killall", "/var/jb/usr/bin/killall", "/bin/killall", NULL };
	pid_t pid = 0;
	for (int i = 0; paths[i]; i++) {
		if (posix_spawn(&pid, paths[i], NULL, NULL, argv, environ) == 0) return YES;
	}
	HBKillSpringBoardByPid();
	return YES;
}

#pragma mark - 小控件

@interface HBSwitch : UISwitch
@property (nonatomic, copy) NSString *hbKey;
@property (nonatomic, assign) BOOL hbInteger;
@end
@implementation HBSwitch @end

@interface HBLinkButton : UIButton
@property (nonatomic, copy) NSString *hbDetailClass;
@property (nonatomic, copy) NSString *hbGroupKey;
@end
@implementation HBLinkButton @end

@interface HBButton : UIButton
@property (nonatomic, copy) NSString *hbAction;
@end
@implementation HBButton @end

@interface HB4RootListController ()
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *contentStack;
@property (nonatomic, strong) NSMutableDictionary<NSString *, HBSwitch *> *switches;
@property (nonatomic, strong) UILabel *globalModeValueLabel;
@end

@implementation HB4RootListController

#pragma mark - 生命周期

- (void)loadView {
	[super loadView];
	if (!self.view) {
		self.view = [[UIView alloc] initWithFrame:[UIScreen mainScreen].bounds];
	}
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"HomeBackRing";
	self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
	[self hb_setupScrollView];
	[self hb_reloadContent];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	if (!self.contentStack) {
		[self hb_setupScrollView];
		[self hb_reloadContent];
	} else {
		[self hb_syncControls];
	}
}

- (NSArray *)specifiers {
	// PSViewController 不参与 specifier 渲染；保留空实现，防止 Settings 误调用。
	return @[];
}

#pragma mark - 页面骨架

- (void)hb_setupScrollView {
	self.scrollView = [[UIScrollView alloc] initWithFrame:CGRectZero];
	self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
	self.scrollView.alwaysBounceVertical = YES;
	self.scrollView.showsVerticalScrollIndicator = YES;
	self.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAutomatic;
	[self.view addSubview:self.scrollView];

	self.contentStack = [[UIStackView alloc] initWithFrame:CGRectZero];
	self.contentStack.translatesAutoresizingMaskIntoConstraints = NO;
	self.contentStack.axis = UILayoutConstraintAxisVertical;
	self.contentStack.alignment = UIStackViewAlignmentFill;
	self.contentStack.spacing = 22;
	self.contentStack.layoutMargins = UIEdgeInsetsMake(16, 16, 32, 16);
	self.contentStack.layoutMarginsRelativeArrangement = YES;
	[self.scrollView addSubview:self.contentStack];

	[NSLayoutConstraint activateConstraints:@[
		[self.scrollView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
		[self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
		[self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
		[self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
		[self.contentStack.topAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.topAnchor],
		[self.contentStack.bottomAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.bottomAnchor],
		[self.contentStack.leadingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.leadingAnchor],
		[self.contentStack.trailingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.trailingAnchor],
		[self.contentStack.widthAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.widthAnchor],
	]];
}

- (void)hb_reloadContent {
	for (UIView *view in self.contentStack.arrangedSubviews) {
		[self.contentStack removeArrangedSubview:view];
		[view removeFromSuperview];
	}
	self.switches = [NSMutableDictionary dictionary];

	NSMutableArray *introViews = [NSMutableArray array];

	UIImage *appIcon = [UIImage imageNamed:@"HomeBackRing.png" inBundle:[NSBundle bundleForClass:[self class]] compatibleWithTraitCollection:nil];
	if (!appIcon) appIcon = [UIImage imageNamed:@"HomeBackRing.png"];
	if (appIcon) {
		UIImageView *iconView = [[UIImageView alloc] initWithImage:appIcon];
		iconView.translatesAutoresizingMaskIntoConstraints = NO;
		iconView.contentMode = UIViewContentModeScaleAspectFit;
		iconView.layer.cornerRadius = 13;
		iconView.clipsToBounds = YES;
		[iconView.widthAnchor constraintEqualToConstant:58].active = YES;
		[iconView.heightAnchor constraintEqualToConstant:58].active = YES;
		[introViews addObject:iconView];
	}

	UILabel *header = [self hb_labelWithText:@"HomeBackRing"
	                                   font:[UIFont systemFontOfSize:32 weight:UIFontWeightSemibold]
	                                  color:[UIColor labelColor]];
	header.textAlignment = NSTextAlignmentCenter;
	[introViews addObject:header];

	UILabel *subheader = [self hb_labelWithText:@"HomeBackRing By 大飞鱼"
	                                      font:[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]
	                                     color:[UIColor secondaryLabelColor]];
	subheader.textAlignment = NSTextAlignmentCenter;
	subheader.numberOfLines = 0;
	[introViews addObject:subheader];

	UILabel *hint = [self hb_labelWithText:@"4.0.23.25 · 碰环/机械按压返回 · 长按回主页"
	                                  font:[UIFont preferredFontForTextStyle:UIFontTextStyleCaption1]
	                                 color:[UIColor tertiaryLabelColor]];
	hint.textAlignment = NSTextAlignmentCenter;
	hint.numberOfLines = 0;
	[introViews addObject:hint];

	UIStackView *intro = [[UIStackView alloc] initWithArrangedSubviews:introViews];
	intro.axis = UILayoutConstraintAxisVertical;
	intro.alignment = UIStackViewAlignmentCenter;
	intro.spacing = 6;
	[self.contentStack addArrangedSubview:intro];

	NSArray *entries = @[
		[self hb_groupRowWithTitle:@"快速设置" groupKey:@"quick"],
		[self hb_linkRowWithTitle:@"应用管理" detailClass:@"HBAppListController" iconName:@"square.stack.3d.up"],
		[self hb_groupRowWithTitle:@"广告跳过" groupKey:@"ad"],
		[self hb_groupRowWithTitle:@"诊断与日志" groupKey:@"diag"],
		[self hb_groupRowWithTitle:@"高级" groupKey:@"advanced"],
		[self hb_linkRowWithTitle:@"使用说明" detailClass:@"HBHelpController" iconName:@"book.closed"]
	];
	for (UIView *entry in entries) {
		[self hb_addSectionWithTitle:nil footer:nil rows:@[ entry ]];
	}

	// 打赏作者：微信/支付宝同号，点击弹窗可一键复制
	[self hb_addSectionWithTitle:nil footer:@"如果觉得好用，欢迎打赏支持作者" rows:@[ [self hb_donateRow] ]];
}

- (UIView *)hb_donateRow {
	UIView *row = [self hb_rowContainer];
	[row.heightAnchor constraintEqualToConstant:56].active = YES;

	UIImageView *iconView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"heart.fill"]];
	iconView.translatesAutoresizingMaskIntoConstraints = NO;
	iconView.tintColor = [UIColor systemPinkColor];
	iconView.contentMode = UIViewContentModeScaleAspectFit;
	[row addSubview:iconView];

	UILabel *label = [self hb_labelWithText:@"打赏作者"
	                                  font:[UIFont preferredFontForTextStyle:UIFontTextStyleBody]
	                                 color:[UIColor labelColor]];
	UILabel *detail = [self hb_labelWithText:@"微信收款码"
	                                   font:[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]
	                                  color:[UIColor secondaryLabelColor]];
	detail.textAlignment = NSTextAlignmentRight;
	UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
	chevron.translatesAutoresizingMaskIntoConstraints = NO;
	chevron.tintColor = [UIColor tertiaryLabelColor];
	[row addSubview:label];
	[row addSubview:detail];
	[row addSubview:chevron];

	HBButton *button = [HBButton buttonWithType:UIButtonTypeCustom];
	button.translatesAutoresizingMaskIntoConstraints = NO;
	button.backgroundColor = [UIColor clearColor];
	[button addTarget:self action:@selector(hb_showDonate:) forControlEvents:UIControlEventTouchUpInside];
	[row addSubview:button];

	[NSLayoutConstraint activateConstraints:@[
		[iconView.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
		[iconView.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
		[iconView.widthAnchor constraintEqualToConstant:24],
		[iconView.heightAnchor constraintEqualToConstant:24],
		[label.leadingAnchor constraintEqualToAnchor:iconView.trailingAnchor constant:12],
		[label.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
		[detail.trailingAnchor constraintEqualToAnchor:chevron.leadingAnchor constant:-8],
		[detail.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
		[chevron.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
		[chevron.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
		[button.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
		[button.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
		[button.topAnchor constraintEqualToAnchor:row.topAnchor],
		[button.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
	]];
	return row;
}

- (void)hb_showDonate:(id)sender {
	UIImage *qr = [UIImage imageNamed:@"DonateQR" inBundle:[NSBundle bundleForClass:[self class]] compatibleWithTraitCollection:nil];
	if (!qr) qr = [UIImage imageNamed:@"DonateQR"];
	if (!qr) {
		[self hb_alert:@"收款码加载失败" message:@"找不到 DonateQR 图片资源。"];
		return;
	}
	UIViewController *vc = [[UIViewController alloc] init];
	vc.view.backgroundColor = [UIColor systemGroupedBackgroundColor];
	vc.title = @"打赏作者";
	vc.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(hb_dismissDonate:)];

	UIImageView *imgView = [[UIImageView alloc] initWithImage:qr];
	imgView.translatesAutoresizingMaskIntoConstraints = NO;
	imgView.contentMode = UIViewContentModeScaleAspectFit;
	imgView.backgroundColor = [UIColor whiteColor];
	imgView.layer.cornerRadius = 12;
	imgView.clipsToBounds = YES;
	[vc.view addSubview:imgView];

	UILabel *tip = [self hb_labelWithText:@"微信扫码打赏，感谢支持！"
	                                font:[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]
	                               color:[UIColor secondaryLabelColor]];
	tip.textAlignment = NSTextAlignmentCenter;
	[vc.view addSubview:tip];

	[NSLayoutConstraint activateConstraints:@[
		[imgView.leadingAnchor constraintEqualToAnchor:vc.view.leadingAnchor constant:24],
		[imgView.trailingAnchor constraintEqualToAnchor:vc.view.trailingAnchor constant:-24],
		[imgView.topAnchor constraintEqualToAnchor:vc.view.safeAreaLayoutGuide.topAnchor constant:24],
		[imgView.heightAnchor constraintLessThanOrEqualToAnchor:vc.view.heightAnchor multiplier:0.75],
		[tip.topAnchor constraintEqualToAnchor:imgView.bottomAnchor constant:16],
		[tip.leadingAnchor constraintEqualToAnchor:vc.view.leadingAnchor constant:16],
		[tip.trailingAnchor constraintEqualToAnchor:vc.view.trailingAnchor constant:-16],
	]];

	UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
	nav.modalPresentationStyle = UIModalPresentationPageSheet;
	[self presentViewController:nav animated:YES completion:nil];
}

- (void)hb_dismissDonate:(id)sender {
	[self dismissViewControllerAnimated:YES completion:nil];
}

- (void)hb_addSectionWithTitle:(NSString *)title footer:(NSString *)footer rows:(NSArray<UIView *> *)rows {
	UIStackView *section = [[UIStackView alloc] init];
	section.axis = UILayoutConstraintAxisVertical;
	section.spacing = 8;

	if (title.length) {
		UILabel *label = [self hb_labelWithText:title
		                                  font:[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]
		                                 color:[UIColor secondaryLabelColor]];
		label.font = [UIFont boldSystemFontOfSize:13];
		[section addArrangedSubview:label];
	}

	[section addArrangedSubview:[self hb_cardWithRows:rows]];

	if (footer.length) {
		UILabel *label = [self hb_labelWithText:footer
		                                  font:[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]
		                                 color:[UIColor secondaryLabelColor]];
		label.numberOfLines = 0;
		[section addArrangedSubview:label];
	}

	[self.contentStack addArrangedSubview:section];
}

- (UIView *)hb_cardWithRows:(NSArray<UIView *> *)rows {
	UIStackView *card = [[UIStackView alloc] init];
	card.axis = UILayoutConstraintAxisVertical;
	card.spacing = 0;
	card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
	card.layer.cornerRadius = 10;
	card.clipsToBounds = YES;

	for (NSUInteger i = 0; i < rows.count; i++) {
		[card addArrangedSubview:rows[i]];
		if (i + 1 < rows.count) {
			UIView *separator = [[UIView alloc] init];
			separator.translatesAutoresizingMaskIntoConstraints = NO;
			separator.backgroundColor = [UIColor separatorColor];
			[card addArrangedSubview:separator];
			[separator.heightAnchor constraintEqualToConstant:0.5].active = YES;
			[separator.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16].active = YES;
		}
	}
	return card;
}

#pragma mark - 行构建

- (UIView *)hb_groupRowWithTitle:(NSString *)title groupKey:(NSString *)key {
	NSString *detailClass = [key isEqualToString:@"ad"] ? @"HBAdSkipController" : @"HBSettingsGroupController";
	NSDictionary *icons = @{
		@"quick" : @"slider.horizontal.3",
		@"ad" : @"hand.raised.slash",
		@"diag" : @"stethoscope",
		@"advanced" : @"gearshape"
	};
	UIView *row = [self hb_linkRowWithTitle:title detailClass:detailClass iconName:icons[key]];
	for (UIView *view in row.subviews) {
		if ([view isKindOfClass:[HBLinkButton class]]) {
			((HBLinkButton *)view).hbGroupKey = key;
			break;
		}
	}
	return row;
}

- (UILabel *)hb_labelWithText:(NSString *)text font:(UIFont *)font color:(UIColor *)color {
	UILabel *label = [[UILabel alloc] init];
	label.translatesAutoresizingMaskIntoConstraints = NO;
	label.text = text;
	label.font = font;
	label.textColor = color;
	label.numberOfLines = 1;
	return label;
}

- (UIView *)hb_rowContainer {
	UIView *row = [[UIView alloc] init];
	row.translatesAutoresizingMaskIntoConstraints = NO;
	[row.heightAnchor constraintEqualToConstant:50].active = YES;
	return row;
}

- (UIView *)hb_switchRowWithTitle:(NSString *)title key:(NSString *)key defaultValue:(BOOL)defaultValue integer:(BOOL)integer {
	UIView *row = [self hb_rowContainer];
	UILabel *label = [self hb_labelWithText:title
	                                  font:[UIFont preferredFontForTextStyle:UIFontTextStyleBody]
	                                 color:[UIColor labelColor]];
	[row addSubview:label];

	HBSwitch *toggle = [[HBSwitch alloc] init];
	toggle.translatesAutoresizingMaskIntoConstraints = NO;
	toggle.hbKey = key;
	toggle.hbInteger = integer;
	id value = [HBConfig configValueForKey:key];
	toggle.on = value ? [value boolValue] : defaultValue;
	[toggle addTarget:self action:@selector(hb_switchChanged:) forControlEvents:UIControlEventValueChanged];
	[row addSubview:toggle];

	[NSLayoutConstraint activateConstraints:@[
		[label.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
		[label.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
		[label.trailingAnchor constraintLessThanOrEqualToAnchor:toggle.leadingAnchor constant:-12],
		[toggle.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
		[toggle.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
	]];

	self.switches[key] = toggle;
	return row;
}

- (UIView *)hb_globalModeRow {
	UIView *row = [self hb_rowContainer];
	UILabel *label = [self hb_labelWithText:@"返回模式"
	                                  font:[UIFont preferredFontForTextStyle:UIFontTextStyleBody]
	                                 color:[UIColor labelColor]];
	UILabel *value = [self hb_labelWithText:@""
	                                   font:[UIFont preferredFontForTextStyle:UIFontTextStyleBody]
	                                  color:[UIColor secondaryLabelColor]];
	value.textAlignment = NSTextAlignmentRight;
	value.adjustsFontSizeToFitWidth = YES;
	value.minimumScaleFactor = 0.7;
	UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
	chevron.translatesAutoresizingMaskIntoConstraints = NO;
	chevron.tintColor = [UIColor tertiaryLabelColor];
	[row addSubview:label];
	[row addSubview:value];
	[row addSubview:chevron];

	HBButton *button = [HBButton buttonWithType:UIButtonTypeCustom];
	button.translatesAutoresizingMaskIntoConstraints = NO;
	button.backgroundColor = [UIColor clearColor];
	[button addTarget:self action:@selector(hb_selectGlobalMode:) forControlEvents:UIControlEventTouchUpInside];
	[row addSubview:button];

	[NSLayoutConstraint activateConstraints:@[
		[label.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
		[label.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
		[value.leadingAnchor constraintGreaterThanOrEqualToAnchor:label.trailingAnchor constant:12],
		[value.trailingAnchor constraintEqualToAnchor:chevron.leadingAnchor constant:-8],
		[value.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
		[chevron.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
		[chevron.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
		[button.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
		[button.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
		[button.topAnchor constraintEqualToAnchor:row.topAnchor],
		[button.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
	]];

	self.globalModeValueLabel = value;
	return row;
}

- (UIView *)hb_linkRowWithTitle:(NSString *)title detailClass:(NSString *)detailClass {
	return [self hb_linkRowWithTitle:title detailClass:detailClass iconName:nil];
}

- (UIView *)hb_linkRowWithTitle:(NSString *)title detailClass:(NSString *)detailClass iconName:(NSString *)iconName {
	UIView *row = [self hb_rowContainer];
	[row.heightAnchor constraintEqualToConstant:56].active = YES;

	UIImageView *iconView = nil;
	if (iconName.length) {
		UIImage *image = [UIImage systemImageNamed:iconName];
		if (image) {
			iconView = [[UIImageView alloc] initWithImage:image];
			iconView.translatesAutoresizingMaskIntoConstraints = NO;
			iconView.tintColor = [UIColor systemBlueColor];
			iconView.contentMode = UIViewContentModeScaleAspectFit;
			[row addSubview:iconView];
		}
	}

	UILabel *label = [self hb_labelWithText:title
	                                  font:[UIFont preferredFontForTextStyle:UIFontTextStyleBody]
	                                 color:[UIColor labelColor]];
	UIImageView *chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
	chevron.translatesAutoresizingMaskIntoConstraints = NO;
	chevron.tintColor = [UIColor tertiaryLabelColor];
	[row addSubview:label];
	[row addSubview:chevron];

	HBLinkButton *button = [HBLinkButton buttonWithType:UIButtonTypeCustom];
	button.translatesAutoresizingMaskIntoConstraints = NO;
	button.hbDetailClass = detailClass;
	button.backgroundColor = [UIColor clearColor];
	[button addTarget:self action:@selector(hb_openDetail:) forControlEvents:UIControlEventTouchUpInside];
	[row addSubview:button];

	NSMutableArray *constraints = [NSMutableArray array];
	if (iconView) {
		[constraints addObjectsFromArray:@[
			[iconView.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16],
			[iconView.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
			[iconView.widthAnchor constraintEqualToConstant:24],
			[iconView.heightAnchor constraintEqualToConstant:24],
			[label.leadingAnchor constraintEqualToAnchor:iconView.trailingAnchor constant:14]
		]];
	} else {
		[constraints addObject:[label.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:16]];
	}
	[constraints addObjectsFromArray:@[
		[label.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
		[label.trailingAnchor constraintLessThanOrEqualToAnchor:chevron.leadingAnchor constant:-12],
		[chevron.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-16],
		[chevron.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
		[button.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
		[button.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
		[button.topAnchor constraintEqualToAnchor:row.topAnchor],
		[button.bottomAnchor constraintEqualToAnchor:row.bottomAnchor]
	]];
	[NSLayoutConstraint activateConstraints:constraints];
	return row;
}

- (UIView *)hb_buttonRowWithTitle:(NSString *)title action:(NSString *)action {
	UIView *row = [self hb_rowContainer];
	HBButton *button = [HBButton buttonWithType:UIButtonTypeSystem];
	button.translatesAutoresizingMaskIntoConstraints = NO;
	button.hbAction = action;
	button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
	button.contentEdgeInsets = UIEdgeInsetsMake(0, 16, 0, 16);
	[button setTitle:title forState:UIControlStateNormal];
	button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
	[button addTarget:self action:@selector(hb_actionButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
	[row addSubview:button];
	[NSLayoutConstraint activateConstraints:@[
		[button.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
		[button.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
		[button.topAnchor constraintEqualToAnchor:row.topAnchor],
		[button.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
	]];
	return row;
}

#pragma mark - 控件同步与动作

- (void)hb_syncControls {
	id enabled = [HBConfig configValueForKey:@"Enabled"];
	id preferNative = [HBConfig configValueForKey:@"PreferNative"];
	id unknown = [HBConfig configValueForKey:@"UnknownPolicy"];
	id diagnostics = [HBConfig configValueForKey:@"Diagnostics"];
	self.switches[@"Enabled"].on = enabled ? [enabled boolValue] : YES;
	self.switches[@"PreferNative"].on = preferNative ? [preferNative boolValue] : NO;
	self.switches[@"UnknownPolicy"].on = unknown ? ([unknown integerValue] == 1) : NO;
	self.switches[@"Diagnostics"].on = diagnostics ? [diagnostics boolValue] : NO;

	id global = [HBConfig configValueForKey:@"GlobalMode"];
	HBGlobalMode mode = global ? (HBGlobalMode)[global integerValue] : HBGlobalModeGeneric;
	self.globalModeValueLabel.text = HBStringFromGlobalMode(mode);
}

- (void)hb_switchChanged:(HBSwitch *)sender {
	id value = sender.hbInteger ? @(sender.isOn ? 1 : 0) : @(sender.isOn);
	[HBConfig setConfigValue:value forKey:sender.hbKey];
}

- (void)hb_selectGlobalMode:(id)sender {
	UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"返回模式"
	                                                               message:nil
	                                                        preferredStyle:UIAlertControllerStyleActionSheet];
	__weak typeof(self) weakSelf = self;
	[sheet addAction:[UIAlertAction actionWithTitle:@"通用（全部 App 生效）"
	                                          style:UIAlertActionStyleDefault
	                                        handler:^(UIAlertAction *action) {
		[HBConfig setConfigValue:@(HBGlobalModeGeneric) forKey:@"GlobalMode"];
		[weakSelf hb_syncControls];
	}]];
	[sheet addAction:[UIAlertAction actionWithTitle:@"仅已配置 App 生效"
	                                          style:UIAlertActionStyleDefault
	                                        handler:^(UIAlertAction *action) {
		[HBConfig setConfigValue:@(HBGlobalModeProfilesOnly) forKey:@"GlobalMode"];
		[weakSelf hb_syncControls];
	}]];
	[sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	if (sheet.popoverPresentationController) {
		sheet.popoverPresentationController.sourceView = self.view;
		sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
	}
	[self presentViewController:sheet animated:YES completion:nil];
}

- (void)hb_openDetail:(HBLinkButton *)sender {
	Class cls = NSClassFromString(sender.hbDetailClass);
	if (!cls) {
		[self hb_alert:@"页面不存在" message:[NSString stringWithFormat:@"找不到控制器 %@。", sender.hbDetailClass]];
		return;
	}
	UIViewController *controller = [[cls alloc] init];
	if (!controller) {
		[self hb_alert:@"页面无法创建" message:sender.hbDetailClass];
		return;
	}
	if (sender.hbGroupKey.length && [controller respondsToSelector:@selector(setSpecifier:)]) {
		PSSpecifier *spec = [PSSpecifier preferenceSpecifierNamed:sender.titleLabel.text ?: @"" target:nil set:NULL get:NULL detail:nil cell:PSLinkCell edit:nil];
		[spec setProperty:sender.hbGroupKey forKey:@"hbGroupKey"];
		((PSViewController *)controller).specifier = spec;
	}
	if ([controller isKindOfClass:[PSViewController class]] && [self respondsToSelector:@selector(pushController:animate:)]) {
		[self pushController:(PSViewController *)controller animate:YES];
	} else if (self.navigationController) {
		[self.navigationController pushViewController:controller animated:YES];
	} else {
		[self presentViewController:controller animated:YES completion:nil];
	}
}

- (void)hb_actionButtonTapped:(HBButton *)sender {
	SEL selector = NSSelectorFromString(sender.hbAction);
	if (![self respondsToSelector:selector]) return;
	void (*imp)(id, SEL, id) = (void (*)(id, SEL, id))[self methodForSelector:selector];
	imp(self, selector, sender);
}

#pragma mark - 手动添加

- (void)manualAddBundleId:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"添加 Bundle ID"
	                                                              message:@"输入要单独配置的 App Bundle ID（例如 com.tencent.xin）"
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
		if (!bid.length || ![bid containsString:@"."]) {
			[weakSelf hb_alert:@"Bundle ID 无效" message:@"需要形如 com.example.app 的完整 Bundle ID。"];
			return;
		}
		NSMutableDictionary *profile = [HBConfig mutableProfileForBundle:bid];
		[HBConfig setProfile:profile forBundle:bid];
		[weakSelf hb_alert:@"已添加" message:[NSString stringWithFormat:@"%@ 已加入 App 配置，可在“App 适配”里继续调整。", bid]];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)adSkipHelp:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"广告跳过说明"
	                                                              message:@"碰环时先识别广告：仅当控件位于广告/开屏容器，或「跳过」文字带倒计时数字时才点击。视频播放、网页、登录授权、看图浮层不会被处理。\n\n全局开关在「快速设置」，每个 App 可在「App 适配 → 该 App → 广告处理」里单独关闭。开启诊断模式后，可在「碰环 / 广告记录」里看到实际命中记录。"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
	[self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 诊断

- (void)importExport:(id)sender {
	[self.navigationController pushViewController:[[HBImportExportController alloc] init] animated:YES];
}

- (void)shareDiagnostics:(id)sender {
	NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"HomeBackRing-4.0.19-诊断报告.txt"];
	NSString *text = [HBDiagnostics reportText];
	NSError *err = nil;
	[text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&err];
	if (err) {
		[self hb_alert:@"导出失败" message:err.localizedDescription];
		return;
	}
	[self hb_shareFile:[NSURL fileURLWithPath:path]];
}

- (void)clearDiagnostics:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空诊断记录"
	                                                              message:@"会删除最近的事件与日志，不影响任何设置。"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	__weak typeof(self) weakSelf = self;
	[alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
		[HBDiagnostics clear];
		[weakSelf hb_alert:@"已清空" message:nil];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 配置

- (void)resetAllSettings:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复默认设置"
	                                                              message:@"会清空所有 App 配置与页面规则，返回默认行为（启用、通用模式、未知 App 通用）。"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	__weak typeof(self) weakSelf = self;
	[alert addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
		[HBConfig resetAll];
		[weakSelf hb_reloadContent];
	}]];
	[self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 重启

- (void)respringNow:(id)sender {
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"重启 SpringBoard"
	                                                              message:@"屏幕会短暂黑屏，正在使用的 App 会退出。确定现在重启？"
	                                                       preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
	[alert addAction:[UIAlertAction actionWithTitle:@"重启" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
		HBRespring();
	}]];
	[self presentViewController:alert animated:YES completion:nil];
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
