// HomeBackRing 4.0 — 配置 / 诊断实现
#import "HBConfig.h"
#import "HBDeviceInfo.h"
#import <UIKit/UIDevice.h>

NSString *const HBConfigDomain = @"com.dafeiyu.homebackring";
NSString *const HBConfigChangedDarwin = @"com.dafeiyu.homebackring.settingschanged";

NSString *const HBAdapterNative = @"native";
NSString *const HBAdapterModal = @"modal";
NSString *const HBAdapterImageTap = @"imageTap";
NSString *const HBAdapterTopBarBack = @"topBarBack";
NSString *const HBAdapterWeChatPhoto = @"wechatPhoto";
NSString *const HBAdapterWeChatChat = @"wechatChat";
NSString *const HBAdapterCoolapk = @"coolapk";
NSString *const HBAdapterDouyinComment = @"douyinComment";

NSString *const HBAdScenarioSplash = @"splash";
NSString *const HBAdScenarioInterstitial = @"interstitial";
NSString *const HBAdScenarioEndcard = @"endcard";
NSString *const HBAdScenarioFeed = @"feed";
NSString *const HBAdScenarioReward = @"reward";
NSString *const HBAdScenarioVideo = @"video";
NSString *const HBAdScenarioWeb = @"web";

// 4.3 远程广告规则 raw 地址（设置页「获取跳过广告更新」从这里拉取）
NSString *const HBAdRulesURL = @"https://raw.githubusercontent.com/3449919932/HomeBackRing/main/AdRules.json";

static NSString *const HBDiagDomain = @"com.dafeiyu.homebackring.diag";
static NSString *const HBDiagEventsKey = @"Events";
static NSString *const HBDiagLogKey = @"Log";
static NSString *const HBDiagExceptionsKey = @"Exceptions";

static NSArray<NSString *> *HBDefaultAdapters(void) {
	static NSArray *arr = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		arr = @[ HBAdapterNative, HBAdapterModal, HBAdapterImageTap, HBAdapterTopBarBack,
		         HBAdapterWeChatPhoto, HBAdapterWeChatChat, HBAdapterCoolapk, HBAdapterDouyinComment ];
	});
	return arr;
}

NSString *HBStringFromAppMode(HBAppMode mode) {
	switch (mode) {
		case HBAppModeInherit:    return @"跟随全局";
		case HBAppModeGeneric:    return @"通用";
		case HBAppModeNativeOnly: return @"仅原生";
		case HBAppModeSafeStop:   return @"安全停止";
		case HBAppModeDisabled:   return @"禁用";
	}
	return @"跟随全局";
}

NSString *HBStringFromGlobalMode(HBGlobalMode mode) {
	switch (mode) {
		case HBGlobalModeGeneric:      return @"通用（全部 App 生效）";
		case HBGlobalModeProfilesOnly: return @"仅已配置 App 生效";
	}
	return @"通用";
}

NSString *HBStringFromUnknownPolicy(HBUnknownPolicy policy) {
	return policy == HBUnknownPolicySafeStop ? @"安全停止" : @"通用";
}

NSArray<NSString *> *HBAllAdapters(void) {
	return HBDefaultAdapters();
}

NSArray<NSDictionary *> *HBAdScenarioDescriptions(void) {
	return @[
		@{ @"key" : HBAdScenarioSplash, @"title" : @"开屏广告", @"risk" : @"低", @"default" : @YES,
		   @"detect" : @"Splash / LaunchScreen 容器、tt_splash_skip_btn、ksad_splash_skip_view、gdt_count_down_view",
		   @"method" : @"识别开屏容器或带倒计时的「跳过 Ns」，点其自身或最近的 UIControl；只在 App 启动阶段处理。" },
		@{ @"key" : HBAdScenarioInterstitial, @"title" : @"插屏 / 弹窗广告", @"risk" : @"中", @"default" : @YES,
		   @"detect" : @"ad_close / iv_close / v_close、yd_saas_interstitial_close_layout、全屏广告容器",
		   @"method" : @"仅处理带明确广告标记的浮层，优先点上/右上角的关闭控件；不影响登录、授权与支付弹窗。" },
		@{ @"key" : HBAdScenarioEndcard, @"title" : @"广告结束页 Endcard", @"risk" : @"低", @"default" : @YES,
		   @"detect" : @"「关闭广告」「进入应用」、纯图标关闭 + CTA、endcard",
		   @"method" : @"广告倒计时结束后出现落地页时点击关闭；同一轮广告允许连续处理多次。" },
		@{ @"key" : HBAdScenarioFeed, @"title" : @"信息流广告", @"risk" : @"高", @"default" : @NO,
		   @"detect" : @"Feed 列表内带 Ad / 广告 标记的卡片",
		   @"method" : @"默认关闭。信息流卡片与普通内容混排，误关风险高；开启后只点明确标注「广告」的关闭按钮。" },
		@{ @"key" : HBAdScenarioReward, @"title" : @"激励视频广告", @"risk" : @"高", @"default" : @NO,
		   @"detect" : @"reward / 激励 / 奖励 容器",
		   @"method" : @"默认关闭。这类广告是用户主动观看以换取奖励，跳过会导致奖励失效。" },
		@{ @"key" : HBAdScenarioVideo, @"title" : @"视频贴片 / 片头广告", @"risk" : @"高", @"default" : @NO,
		   @"detect" : @"AVPlayer / 视频播放器内的「跳过广告」",
		   @"method" : @"默认关闭。明确排除「跳过片头 / 跳过片尾」等播放器正常控件，避免误点正片。" },
		@{ @"key" : HBAdScenarioWeb, @"title" : @"网页广告", @"risk" : @"高", @"default" : @NO,
		   @"detect" : @"WKWebView / UIWebView 中的广告浮层",
		   @"method" : @"默认关闭。网页中的「跳过」含义不统一，优先交给网页自身脚本处理。" }
	];
}

static NSDictionary<NSString *, NSNumber *> *HBAdScenarioDefaults(void) {
	NSMutableDictionary *defaults = [NSMutableDictionary dictionary];
	for (NSDictionary *item in HBAdScenarioDescriptions()) {
		NSString *key = item[@"key"];
		if ([key isKindOfClass:[NSString class]]) defaults[key] = item[@"default"] ?: @NO;
	}
	return defaults.copy;
}

#pragma mark - cfprefs 低层读写

static id HBReadValue(NSString *domain, NSString *key) {
	CFPreferencesAppSynchronize((__bridge CFStringRef)domain);
	CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key,
	                                                (__bridge CFStringRef)domain);
	return v ? (__bridge_transfer id)v : nil;
}

static void HBWriteValue(NSString *domain, NSString *key, id value) {
	CFPreferencesSetAppValue((__bridge CFStringRef)key,
	                         value ? (__bridge CFPropertyListRef)value : NULL,
	                         (__bridge CFStringRef)domain);
	CFPreferencesAppSynchronize((__bridge CFStringRef)domain);
}

static BOOL HBBoolValue(NSString *key, BOOL fallback) {
	id v = HBReadValue(HBConfigDomain, key);
	return v ? [v boolValue] : fallback;
}

static NSInteger HBIntValue(NSString *key, NSInteger fallback) {
	id v = HBReadValue(HBConfigDomain, key);
	return v ? [v integerValue] : fallback;
}

#pragma mark - HBConfig

@interface HBConfig ()
@property (nonatomic, readwrite) BOOL enabled;
@property (nonatomic, readwrite) HBGlobalMode globalMode;
@property (nonatomic, readwrite) BOOL preferNative;
@property (nonatomic, readwrite) HBUnknownPolicy unknownPolicy;
@property (nonatomic, readwrite) BOOL diagnosticsEnabled;
@property (nonatomic, readwrite) NSDictionary<NSString *, NSDictionary *> *apps;
@end

static void HBConfigChangedCallback(CFNotificationCenterRef center, void *observer, CFNotificationName name,
                                    const void *object, CFDictionaryRef userInfo) {
	dispatch_async(dispatch_get_main_queue(), ^{
		[[HBConfig sharedConfig] reload];
	});
}

@implementation HBConfig

+ (instancetype)sharedConfig {
	static HBConfig *cfg = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		cfg = [[HBConfig alloc] init];
	});
	return cfg;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		[self reload];
		CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
		                                HBConfigChangedCallback,
		                                (__bridge CFStringRef)HBConfigChangedDarwin, NULL,
		                                CFNotificationSuspensionBehaviorDeliverImmediately);
	}
	return self;
}

- (void)reload {
	id appsValue = HBReadValue(HBConfigDomain, @"Apps");
	NSDictionary *apps = [appsValue isKindOfClass:[NSDictionary class]] ? appsValue : @{};

	@synchronized (self) {
		_enabled = HBBoolValue(@"Enabled", YES);           // 3.19 默认：开
		_preferNative = HBBoolValue(@"PreferNative", NO);  // 3.19 默认：专用策略优先
		_diagnosticsEnabled = HBBoolValue(@"Diagnostics", NO);
		_globalMode = (HBGlobalMode)HBIntValue(@"GlobalMode", HBGlobalModeGeneric);
		_unknownPolicy = (HBUnknownPolicy)HBIntValue(@"UnknownPolicy", HBUnknownPolicyGeneric);
		_apps = apps;
	}
}

- (NSDictionary *)profileForBundle:(NSString *)bundleId {
	if (!bundleId.length) return nil;
	@synchronized (self) {
		id p = _apps[bundleId];
		return [p isKindOfClass:[NSDictionary class]] ? p : nil;
	}
}

- (HBAppMode)configuredModeForBundle:(NSString *)bundleId {
	NSDictionary *p = [self profileForBundle:bundleId];
	if (!p) return HBAppModeInherit;
	id enabled = p[@"Enabled"];
	if (enabled && ![enabled boolValue]) return HBAppModeDisabled;
	id mode = p[@"Mode"];
	return mode ? (HBAppMode)[mode integerValue] : HBAppModeInherit;
}

- (HBAppMode)effectiveModeForBundle:(NSString *)bundleId {
	if (!bundleId.length) return HBAppModeSafeStop;

	NSDictionary *p = [self profileForBundle:bundleId];
	HBAppMode configured = [self configuredModeForBundle:bundleId];
	if (p) {
		return configured == HBAppModeInherit ? HBAppModeGeneric : configured;
	}

	@synchronized (self) {
		if (_globalMode == HBGlobalModeProfilesOnly) return HBAppModeSafeStop;
		if (_unknownPolicy == HBUnknownPolicySafeStop) return HBAppModeSafeStop;
	}
	return HBAppModeGeneric;
}

- (HBAppMode)modeForBundle:(NSString *)bundleId pageKey:(NSString *)pageKey {
	HBAppMode base = [self effectiveModeForBundle:bundleId];
	if (base == HBAppModeDisabled || base == HBAppModeSafeStop) return base;
	if (!pageKey.length) return base;

	NSDictionary *p = [self profileForBundle:bundleId];
	id rules = p[@"PageRules"];
	if (![rules isKindOfClass:[NSArray class]]) return base;

	for (id item in (NSArray *)rules) {
		if (![item isKindOfClass:[NSDictionary class]]) continue;
		NSDictionary *rule = item;
		NSString *match = rule[@"Match"];
		if (![match isKindOfClass:[NSString class]] || !match.length) continue;
		if ([pageKey rangeOfString:match options:NSCaseInsensitiveSearch].location == NSNotFound) continue;
		id mode = rule[@"Mode"];
		if (!mode) continue;
		HBAppMode ruleMode = (HBAppMode)[mode integerValue];
		if (ruleMode < HBAppModeGeneric || ruleMode > HBAppModeDisabled) continue;
		return ruleMode;
	}
	return base;
}

- (BOOL)adapterEnabled:(NSString *)adapter forBundle:(NSString *)bundleId {
	if (!adapter.length) return NO;
	NSDictionary *p = [self profileForBundle:bundleId];
	id list = p[@"Adapters"];
	if ([list isKindOfClass:[NSArray class]]) {
		for (id item in (NSArray *)list) {
			if ([item isKindOfClass:[NSString class]] && [item isEqualToString:adapter]) return YES;
		}
		return NO;
	}
	return YES; // 未配置时与 3.19 一样全开
}

#pragma mark 设置页写入

+ (id)configValueForKey:(NSString *)key {
	return HBReadValue(HBConfigDomain, key);
}

+ (void)setConfigValue:(id)value forKey:(NSString *)key {
	if (!key.length) return;
	HBWriteValue(HBConfigDomain, key, value);
	[[HBConfig sharedConfig] reload];
	[HBConfig postSettingsChanged];
}

+ (NSMutableDictionary *)mutableProfileForBundle:(NSString *)bundleId {
	NSDictionary *appsRaw = [self configValueForKey:@"Apps"];
	NSDictionary *apps = [appsRaw isKindOfClass:[NSDictionary class]] ? appsRaw : @{};
	id existing = apps[bundleId];
	NSMutableDictionary *profile = [existing isKindOfClass:[NSDictionary class]] ? [existing mutableCopy] : [NSMutableDictionary dictionary];
	if (!profile[@"Mode"]) profile[@"Mode"] = @(HBAppModeInherit);
	if (!profile[@"Enabled"]) profile[@"Enabled"] = @YES;
	if (![profile[@"Adapters"] isKindOfClass:[NSArray class]]) profile[@"Adapters"] = HBDefaultAdapters();
	if (![profile[@"PageRules"] isKindOfClass:[NSArray class]]) profile[@"PageRules"] = @[];
	return profile;
}

+ (void)setProfile:(NSDictionary *)profile forBundle:(NSString *)bundleId {
	if (!bundleId.length || ![profile isKindOfClass:[NSDictionary class]]) return;
	NSDictionary *appsRaw = [self configValueForKey:@"Apps"];
	NSMutableDictionary *all = [appsRaw isKindOfClass:[NSDictionary class]] ? [appsRaw mutableCopy] : [NSMutableDictionary dictionary];
	all[bundleId] = profile;
	[self setConfigValue:all.copy forKey:@"Apps"];
}

+ (void)removeProfileForBundle:(NSString *)bundleId {
	if (!bundleId.length) return;
	NSDictionary *appsRaw = [self configValueForKey:@"Apps"];
	NSMutableDictionary *all = [appsRaw isKindOfClass:[NSDictionary class]] ? [appsRaw mutableCopy] : [NSMutableDictionary dictionary];
	[all removeObjectForKey:bundleId];
	[self setConfigValue:all.copy forKey:@"Apps"];
}

+ (NSDictionary<NSString *, NSNumber *> *)adScenarios {
	NSMutableDictionary *result = [HBAdScenarioDefaults() mutableCopy];
	id stored = HBReadValue(HBConfigDomain, @"AdScenarios");
	if ([stored isKindOfClass:[NSDictionary class]]) {
		for (NSString *key in result.allKeys) {
			id value = stored[key];
			if ([value isKindOfClass:[NSNumber class]]) result[key] = value;
		}
	}
	return result.copy;
}

+ (BOOL)adScenarioEnabled:(NSString *)key {
	if (!key.length) return NO;
	id value = [[self adScenarios] objectForKey:key];
	return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : NO;
}

+ (void)setAdScenario:(NSString *)key enabled:(BOOL)enabled {
	if (!key.length) return;
	NSMutableDictionary *all = [[self adScenarios] mutableCopy];
	all[key] = @(enabled);
	[self setConfigValue:all forKey:@"AdScenarios"];
}

+ (void)resetAdScenarios {
	HBWriteValue(HBConfigDomain, @"AdScenarios", nil);
	[[HBConfig sharedConfig] reload];
	[HBConfig postSettingsChanged];
}

+ (void)resetAll {
	NSArray *keys = @[ @"Enabled", @"GlobalMode", @"PreferNative", @"UnknownPolicy",
	                   @"Diagnostics", @"Apps", @"AdScenarios", @"DetectMode" ];
	for (NSString *key in keys) HBWriteValue(HBConfigDomain, key, nil);
	[[HBConfig sharedConfig] reload];
	[HBConfig postSettingsChanged];
}

+ (void)postSettingsChanged {
	CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
	                                     (__bridge CFStringRef)HBConfigChangedDarwin,
	                                     NULL, NULL, true);
}

@end

#pragma mark - HBDiagnostics

@implementation HBDiagnostics

+ (BOOL)enabled {
	return [HBConfig sharedConfig].diagnosticsEnabled;
}

+ (NSArray *)events {
	id v = HBReadValue(HBDiagDomain, HBDiagEventsKey);
	return [v isKindOfClass:[NSArray class]] ? v : @[];
}

+ (NSArray *)logLines {
	id v = HBReadValue(HBDiagDomain, HBDiagLogKey);
	return [v isKindOfClass:[NSArray class]] ? v : @[];
}

+ (NSArray *)exceptions {
	id v = HBReadValue(HBDiagDomain, HBDiagExceptionsKey);
	return [v isKindOfClass:[NSArray class]] ? v : @[];
}

+ (void)logException:(NSException *)exception context:(NSString *)context {
	if (!exception) return;
	NSArray *symbols = [exception callStackSymbols] ?: @[];
	if (symbols.count > 8) symbols = [symbols subarrayWithRange:NSMakeRange(0, 8)];
	NSDictionary *item = @{
		@"t" : [self stampNow],
		@"n" : exception.name ?: @"NSException",
		@"r" : exception.reason ?: @"(no reason)",
		@"c" : context ?: @"-",
		@"s" : symbols
	};
	NSMutableArray *all = [[self exceptions] mutableCopy];
	[all addObject:item];
	while (all.count > 30) [all removeObjectAtIndex:0];
	HBWriteValue(HBDiagDomain, HBDiagExceptionsKey, all.copy);
}

+ (NSArray<NSDictionary *> *)recentExceptions {
	return [self exceptions];
}

+ (void)clearExceptions {
	HBWriteValue(HBDiagDomain, HBDiagExceptionsKey, @[]);
}

+ (void)writeEvents:(NSArray *)events {
	HBWriteValue(HBDiagDomain, HBDiagEventsKey, events);
}

+ (void)writeLogLines:(NSArray *)lines {
	HBWriteValue(HBDiagDomain, HBDiagLogKey, lines);
}

+ (NSString *)stampNow {
	static NSDateFormatter *fmt = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		fmt = [[NSDateFormatter alloc] init];
		fmt.dateFormat = @"MM-dd HH:mm:ss";
	});
	return [fmt stringFromDate:[NSDate date]];
}

+ (void)log:(NSString *)format, ... {
	if (![self enabled]) return;
	va_list args;
	va_start(args, format);
	NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
	va_end(args);
	if (!line.length) return;

	NSMutableArray *lines = [[self logLines] mutableCopy];
	[lines addObject:[NSString stringWithFormat:@"%@ %@", [self stampNow], line]];
	while (lines.count > 200) [lines removeObjectAtIndex:0];
	[self writeLogLines:lines.copy];
}

+ (void)recordEvent:(NSDictionary *)event {
	if (![self enabled] || ![event isKindOfClass:[NSDictionary class]]) return;
	NSMutableDictionary *ev = [event mutableCopy];
	ev[@"t"] = ev[@"t"] ?: [self stampNow];

	NSMutableArray *events = [[self events] mutableCopy];
	[events addObject:ev.copy];
	while (events.count > 30) [events removeObjectAtIndex:0];
	[self writeEvents:events.copy];
}

+ (NSArray<NSDictionary *> *)recentEvents {
	return [self events];
}

+ (NSArray<NSString *> *)recentLogLines {
	return [self logLines];
}

+ (NSString *)reportText {
	NSMutableString *out = [NSMutableString string];
	[out appendString:@"HomeBackRing 4.0 诊断报告\n"];
	[out appendFormat:@"生成时间：%@\n\n", [self stampNow]];

	// 设备信息：机型 / 系统版本 / 越狱环境，便于定位跨设备差异问题
	[out appendString:@"[设备信息]\n"];
	NSString *machine = [HBDeviceInfo machineIdentifier] ?: @"未知";
	NSString *homeType = [HBDeviceInfo isSolidHomeDevice] ? @"固态压感" :
	                     ([HBDeviceInfo hasMechanicalHome] ? @"机械" : @"无/其他");
	[out appendFormat:@"机型: %@\n", machine];
	[out appendFormat:@"Home 键: %@\n", homeType];
	[out appendFormat:@"系统版本: iOS %@\n", [[UIDevice currentDevice] systemVersion] ?: @"未知"];
	NSString *jbEnv = @"未知";
	NSFileManager *fm = [NSFileManager defaultManager];
	if ([fm fileExistsAtPath:@"/var/jb/.jbroot"]) jbEnv = @"rootHide (roothide)";
	else if ([fm fileExistsAtPath:@"/var/jb"]) jbEnv = @"rootless";
	else if ([fm fileExistsAtPath:@"/usr/lib/TweakInject"]) jbEnv = @"rootful";
	[out appendFormat:@"越狱环境: %@\n\n", jbEnv];

	HBConfig *cfg = [HBConfig sharedConfig];
	[out appendString:@"[配置]\n"];
	[out appendFormat:@"启用: %@\n", cfg.enabled ? @"YES" : @"NO"];
	[out appendFormat:@"全局模式: %@\n", HBStringFromGlobalMode(cfg.globalMode)];
	[out appendFormat:@"原生优先: %@\n", cfg.preferNative ? @"YES" : @"NO"];
	[out appendFormat:@"未知 App: %@\n", HBStringFromUnknownPolicy(cfg.unknownPolicy)];
	[out appendFormat:@"诊断模式: %@\n", cfg.diagnosticsEnabled ? @"YES" : @"NO"];
	[out appendFormat:@"已配置 App: %lu\n\n", (unsigned long)cfg.apps.count];

	[out appendString:@"[最近碰环事件]\n"];
	NSArray *events = [self events];
	if (!events.count) [out appendString:@"（无）\n"];
	for (NSDictionary *ev in events) {
		[out appendFormat:@"%@ | %@ | %@ | %@ | %@\n",
		 ev[@"t"] ?: @"-", ev[@"b"] ?: @"-", ev[@"pg"] ?: @"-",
		 ev[@"m"] ?: @"-", ev[@"r"] ?: @"-"];
	}

	[out appendString:@"\n[日志]\n"];
	NSArray *lines = [self logLines];
	if (!lines.count) [out appendString:@"（无）\n"];
	for (NSString *line in lines) [out appendFormat:@"%@\n", line];

	[out appendString:@"\n[设置页异常]\n"];
	NSArray *exceptions = [self exceptions];
	if (!exceptions.count) [out appendString:@"（无）\n"];
	for (NSDictionary *ex in exceptions) {
		[out appendFormat:@"%@ | %@ | %@ | %@\n", ex[@"t"] ?: @"-", ex[@"n"] ?: @"-",
		 ex[@"c"] ?: @"-", ex[@"r"] ?: @"-"];
		for (NSString *sym in (NSArray *)(ex[@"s"] ?: @[])) [out appendFormat:@"    %@\n", sym];
	}
	return out.copy;
}

+ (void)removeEventAtIndex:(NSUInteger)index {
	NSMutableArray *events = [[self events] mutableCopy];
	if (index >= (NSUInteger)events.count) return;
	[events removeObjectAtIndex:index];
	[self writeEvents:events.copy];
}

+ (void)recordTestEvent {
	NSMutableArray *events = [[self events] mutableCopy];
	[events addObject:@{ @"t" : [self stampNow], @"b" : @"com.dafeiyu.homebackring.selftest",
	                     @"m" : @"selftest", @"r" : @"写入测试", @"pg" : @"功能自检" }];
	while (events.count > 30) [events removeObjectAtIndex:0];
	[self writeEvents:events.copy];
}

+ (void)clearEvents {
	[self writeEvents:@[]];
}

+ (void)clear {
	[self clearEvents];
	[self writeLogLines:@[]];
}

@end

#pragma mark - 内置特殊适配 App 清单

NSArray<NSDictionary *> *HBSpecialAppProfiles(void) {
	static NSArray *profiles = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		profiles = @[
			@{ @"bid" : @"com.xingin.discover",
			   @"name" : @"小红书",
			   @"detail" : @"看图浮层、视频浮层的专属返回；关闭后退回通用返回链",
			   @"keys" : @[ @"xingin" ] },
			@{ @"bid" : @"com.ss.iphone.ugc.aweme.mobile",
			   @"name" : @"抖音",
			   @"detail" : @"评论面板、图片浏览器的专属返回；关闭后退回通用返回链",
			   @"keys" : @[ @"aweme" ] },
			@{ @"bid" : @"com.tencent.mobileqq",
			   @"name" : @"QQ / TIM",
			   @"detail" : @"聊天页键盘两步返回；关闭后退回通用返回链",
			   @"keys" : @[ @"com.tencent.mobileqq", @"com.tencent.mqq", @"com.tencent.tim", @"mqq" ] },
		];
	});
	return profiles;
}

static BOOL HBBundleMatchesKeys(NSString *bundleId, NSArray *keys) {
	for (NSString *key in keys) {
		if (![key isKindOfClass:[NSString class]]) continue;
		// 4.6：抖音真实 bundle id 是 com.ss.iphone.ugc.Aweme（大写 A），
		// 内置清单 key 是 aweme，之前大小写敏感匹配不到。
		if ([[bundleId lowercaseString] containsString:[key lowercaseString]]) return YES;
	}
	return NO;
}

NSDictionary *HBSpecialAppProfileForBundle(NSString *bundleId) {
	if (!bundleId.length) return nil;
	for (NSDictionary *p in HBSpecialAppProfiles()) {
		if ([bundleId isEqualToString:p[@"bid"]]) return p;
		if (HBBundleMatchesKeys(bundleId, p[@"keys"])) return p;
	}
	return nil;
}

BOOL HBIsSpecialAppBundle(NSString *bundleId) {
	return HBSpecialAppProfileForBundle(bundleId) != nil;
}

#pragma mark - 4.3 远程广告规则

NSDictionary *HBRemoteAdRules(void) {
	id raw = HBReadValue(HBConfigDomain, @"AdRules");
	if ([raw isKindOfClass:[NSDictionary class]]) return (NSDictionary *)raw;
	// 沙盒兜底：App 侧读不到全局 plist
	NSArray *paths = @[
		@"/var/jb/var/mobile/Library/Preferences/com.dafeiyu.homebackring.plist",
		@"/private/var/mobile/Library/Preferences/com.dafeiyu.homebackring.plist",
		@"/var/mobile/Library/Preferences/com.dafeiyu.homebackring.plist"
	];
	for (NSString *p in paths) {
		NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:p];
		if ([d[@"AdRules"] isKindOfClass:[NSDictionary class]]) return d[@"AdRules"];
	}
	return nil;
}

NSArray<NSString *> *HBAdTokensFor(NSString *key, NSArray<NSString *> *fallback) {
	NSMutableArray *result = [NSMutableArray arrayWithArray:fallback ?: @[]];
	NSDictionary *rules = HBRemoteAdRules();
	id extra = rules[key];
	if ([extra isKindOfClass:[NSArray class]]) {
		for (id item in (NSArray *)extra) {
			if ([item isKindOfClass:[NSString class]] && [item length] && ![result containsObject:item]) {
				[result addObject:item];
			}
		}
	}
	return result.copy;
}
