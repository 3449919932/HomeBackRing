// HomeBackRing 4.0 — 配置 / 诊断实现
#import "HBConfig.h"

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

static NSString *const HBDiagDomain = @"com.dafeiyu.homebackring.diag";
static NSString *const HBDiagEventsKey = @"Events";
static NSString *const HBDiagLogKey = @"Log";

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
		case HBAppModeGeneric:    return @"通用（3.19）";
		case HBAppModeNativeOnly: return @"仅原生";
		case HBAppModeSafeStop:   return @"安全停止";
		case HBAppModeDisabled:   return @"禁用";
	}
	return @"跟随全局";
}

NSString *HBStringFromGlobalMode(HBGlobalMode mode) {
	switch (mode) {
		case HBGlobalModeGeneric:      return @"3.19 通用（全部 App 生效）";
		case HBGlobalModeProfilesOnly: return @"仅已配置 App 生效";
	}
	return @"3.19 通用";
}

NSString *HBStringFromUnknownPolicy(HBUnknownPolicy policy) {
	return policy == HBUnknownPolicySafeStop ? @"安全停止" : @"通用（3.19）";
}

NSArray<NSString *> *HBAllAdapters(void) {
	return HBDefaultAdapters();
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
@property (nonatomic, readwrite) NSArray<NSString *> *blacklist;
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
	id blacklistValue = HBReadValue(HBConfigDomain, @"Blacklist");
	NSDictionary *apps = [appsValue isKindOfClass:[NSDictionary class]] ? appsValue : @{};
	NSArray *blacklist = [blacklistValue isKindOfClass:[NSArray class]] ? blacklistValue : @[];

	NSMutableArray *cleanBlacklist = [NSMutableArray array];
	for (id item in blacklist) {
		if ([item isKindOfClass:[NSString class]] && [item length]) [cleanBlacklist addObject:item];
	}

	@synchronized (self) {
		_enabled = HBBoolValue(@"Enabled", YES);           // 3.19 默认：开
		_preferNative = HBBoolValue(@"PreferNative", NO);  // 3.19 默认：专用策略优先
		_diagnosticsEnabled = HBBoolValue(@"Diagnostics", NO);
		_globalMode = (HBGlobalMode)HBIntValue(@"GlobalMode", HBGlobalModeGeneric);
		_unknownPolicy = (HBUnknownPolicy)HBIntValue(@"UnknownPolicy", HBUnknownPolicyGeneric);
		_apps = apps;
		_blacklist = cleanBlacklist.copy;
	}
}

- (BOOL)isBlacklisted:(NSString *)bundleId {
	if (!bundleId.length) return NO;
	@synchronized (self) {
		return [_blacklist containsObject:bundleId];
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
	if ([self isBlacklisted:bundleId]) return HBAppModeDisabled;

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

+ (void)setBlacklist:(NSArray<NSString *> *)blacklist {
	NSArray *safe = [blacklist isKindOfClass:[NSArray class]] ? blacklist : @[];
	[self setConfigValue:safe forKey:@"Blacklist"];
}

+ (void)resetAll {
	NSArray *keys = @[ @"Enabled", @"GlobalMode", @"PreferNative", @"UnknownPolicy",
	                   @"Diagnostics", @"Apps", @"Blacklist" ];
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

	HBConfig *cfg = [HBConfig sharedConfig];
	[out appendString:@"[配置]\n"];
	[out appendFormat:@"启用: %@\n", cfg.enabled ? @"YES" : @"NO"];
	[out appendFormat:@"全局模式: %@\n", HBStringFromGlobalMode(cfg.globalMode)];
	[out appendFormat:@"原生优先: %@\n", cfg.preferNative ? @"YES" : @"NO"];
	[out appendFormat:@"未知 App: %@\n", HBStringFromUnknownPolicy(cfg.unknownPolicy)];
	[out appendFormat:@"诊断模式: %@\n", cfg.diagnosticsEnabled ? @"YES" : @"NO"];
	[out appendFormat:@"已配置 App: %lu，黑名单: %lu\n\n",
	 (unsigned long)cfg.apps.count, (unsigned long)cfg.blacklist.count];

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
	return out.copy;
}

+ (void)clear {
	[self writeEvents:@[]];
	[self writeLogLines:@[]];
}

@end
