// HomeBackRing 4.0.4 — 已安装 App 发现（逐字段容错 + 多 API + 文件系统兜底）
#import "HBAppScanner.h"
#import <objc/runtime.h>
#import <objc/message.h>

@interface UIApplication (HBPrivateIcon)
- (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)bundleID
                                              format:(unsigned)format
                                               scale:(CGFloat)scale;
@end

@implementation HBAppRecord
@end

@interface HBAppScanner ()
@property (nonatomic, strong) NSArray<HBAppRecord *> *apps;
@property (nonatomic, strong) NSMutableDictionary<NSString *, UIImage *> *iconCache;
@end

@implementation HBAppScanner

+ (instancetype)sharedScanner {
	static HBAppScanner *scanner = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		scanner = [[HBAppScanner alloc] init];
		[scanner refresh];
	});
	return scanner;
}

- (NSMutableDictionary *)iconCache {
	if (!_iconCache) _iconCache = [NSMutableDictionary dictionary];
	return _iconCache;
}

static id HBSafeValue(id obj, NSString *key) {
	@try {
		id v = [obj valueForKey:key];
		return v ?: nil;
	} @catch (NSException *e) {
		return nil;
	}
}

- (void)addProxy:(id)proxy into:(NSMutableDictionary<NSString *, HBAppRecord *> *)map {
	NSString *bid = HBSafeValue(proxy, @"bundleIdentifier");
	if (![bid isKindOfClass:[NSString class]] || !bid.length) return;
	if (map[bid]) return;
	NSString *name = HBSafeValue(proxy, @"localizedName");
	if (![name isKindOfClass:[NSString class]] || !name.length) name = bid;
	NSString *type = HBSafeValue(proxy, @"applicationType");
	if (![type isKindOfClass:[NSString class]] || !type.length) type = @"User";
	// TrollStore / 侧载 App：容器路径判断优先，避免被 LS 标成 System
	NSString *bundlePath = nil;
	id url = HBSafeValue(proxy, @"bundleURL");
	if ([url isKindOfClass:[NSURL class]]) bundlePath = ((NSURL *)url).path;
	if (!bundlePath.length) {
		id container = HBSafeValue(proxy, @"bundleContainerURL");
		if ([container isKindOfClass:[NSURL class]]) bundlePath = ((NSURL *)container).path;
	}
	if ([bundlePath containsString:@"/containers/Bundle/Application/"]) {
		// 真系统 App 在 /System/Library 或 /Applications；容器里的“System”基本都是巨魔/侧载
		type = [type isEqualToString:@"System"] ? @"Sideload" : @"User";
	}
	if ([type isEqualToString:@"Hidden"] || [type isEqualToString:@"Internal"]) return;
	HBAppRecord *rec = [[HBAppRecord alloc] init];
	rec.bundleId = bid;
	rec.name = name;
	rec.type = type;
	map[bid] = rec;
}

- (void)scanFilesystemInto:(NSMutableDictionary<NSString *, HBAppRecord *> *)map {
	// TrollStore / 越狱安装的 App 有时不在 LSApplicationWorkspace 列表里
	NSArray *roots = @[ @"/var/containers/Bundle/Application", @"/Applications" ];
	for (NSString *root in roots) {
		NSArray *dirs = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:root error:NULL];
		for (NSString *dir in dirs) {
			NSString *dirPath = [root stringByAppendingPathComponent:dir];
			NSArray *inners = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dirPath error:NULL];
			for (NSString *inner in inners) {
				if (![inner.pathExtension isEqualToString:@"app"]) continue;
				NSString *plistPath = [dirPath stringByAppendingPathComponent:
				                       [inner stringByAppendingPathComponent:@"Info.plist"]];
				NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:plistPath];
				if (![info isKindOfClass:[NSDictionary class]]) continue;
				NSString *bid = info[@"CFBundleIdentifier"];
				if (![bid isKindOfClass:[NSString class]] || !bid.length) continue;
				if (map[bid]) continue;
				NSString *name = info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: bid;
				HBAppRecord *rec = [[HBAppRecord alloc] init];
				rec.bundleId = bid;
				rec.name = [name isKindOfClass:[NSString class]] ? name : bid;
				rec.type = @"User";
				map[bid] = rec;
			}
		}
	}
}

- (void)refresh {
	NSMutableDictionary<NSString *, HBAppRecord *> *map = [NSMutableDictionary dictionary];
	Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
	if (wsClass && [wsClass respondsToSelector:NSSelectorFromString(@"defaultWorkspace")]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
		id workspace = [wsClass performSelector:NSSelectorFromString(@"defaultWorkspace")];
		if ([workspace respondsToSelector:NSSelectorFromString(@"allInstalledApplications")]) {
			NSArray *proxies = [workspace performSelector:NSSelectorFromString(@"allInstalledApplications")];
			for (id proxy in proxies) [self addProxy:proxy into:map];
		}
		// 补充枚举 API（部分系统版本 allInstalledApplications 不完整）
		SEL enumerateSel = NSSelectorFromString(@"enumerateInstalledApplications:withBlock:");
		if ([workspace respondsToSelector:enumerateSel]) {
			typedef void (*EnumFn)(id, SEL, unsigned, void (^)(id, BOOL *));
			EnumFn fn = (EnumFn)objc_msgSend;
			@try {
				fn(workspace, enumerateSel, 0, ^(id proxy, BOOL *stop) {
					[self addProxy:proxy into:map];
				});
			} @catch (NSException *e) {}
		}
#pragma clang diagnostic pop
	}
	[self scanFilesystemInto:map];

	NSArray *records = map.allValues;
	records = [records sortedArrayUsingComparator:^NSComparisonResult(HBAppRecord *a, HBAppRecord *b) {
		BOOL aUser = [a.type isEqualToString:@"User"];
		BOOL bUser = [b.type isEqualToString:@"User"];
		if (aUser != bUser) return aUser ? NSOrderedAscending : NSOrderedDescending;
		return [a.name localizedStandardCompare:b.name];
	}];
	self.apps = records;
	[self.iconCache removeAllObjects];
}

- (NSArray<HBAppRecord *> *)allApps {
	if (!self.apps) [self refresh];
	return self.apps ?: @[];
}

- (HBAppRecord *)recordForBundleId:(NSString *)bundleId {
	if (!bundleId.length) return nil;
	for (HBAppRecord *rec in [self allApps]) {
		if ([rec.bundleId isEqualToString:bundleId]) return rec;
	}
	return nil;
}

- (NSString *)displayNameForBundleId:(NSString *)bundleId {
	HBAppRecord *rec = [self recordForBundleId:bundleId];
	if (rec) return rec.name;
	NSArray *parts = [bundleId componentsSeparatedByString:@"."];
	id last = parts.lastObject;
	return [last isKindOfClass:[NSString class]] && [last length] ? last : bundleId;
}

- (UIImage *)iconForBundleId:(NSString *)bundleId {
	if (!bundleId.length) return nil;
	UIImage *cached = self.iconCache[bundleId];
	if (cached) return cached;
	UIApplication *app = [UIApplication sharedApplication];
	SEL sel = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
	UIImage *icon = nil;
	if ([app respondsToSelector:sel]) {
		typedef UIImage *(*IconFn)(id, SEL, NSString *, unsigned, CGFloat);
		IconFn fn = (IconFn)objc_msgSend;
		@try {
			icon = fn(app, sel, bundleId, 2, [UIScreen mainScreen].scale);
			if (!icon) icon = fn(app, sel, bundleId, 0, [UIScreen mainScreen].scale);
		} @catch (NSException *e) { icon = nil; }
	}
	if (icon) self.iconCache[bundleId] = icon;
	return icon;
}

@end
