// HomeBackRing 4.0 — 已安装 App 发现实现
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

- (void)refresh {
	NSMutableArray *records = [NSMutableArray array];
	Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
	if (wsClass && [wsClass respondsToSelector:NSSelectorFromString(@"defaultWorkspace")]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
		id workspace = [wsClass performSelector:NSSelectorFromString(@"defaultWorkspace")];
		if ([workspace respondsToSelector:NSSelectorFromString(@"allInstalledApplications")]) {
			NSArray *proxies = [workspace performSelector:NSSelectorFromString(@"allInstalledApplications")];
			for (id proxy in proxies) {
				NSString *bid = nil;
				NSString *name = nil;
				NSString *type = nil;
				@try {
					bid = [proxy valueForKey:@"bundleIdentifier"];
					name = [proxy valueForKey:@"localizedName"];
					type = [proxy valueForKey:@"applicationType"];
				} @catch (NSException *e) { continue; }
				if (![bid isKindOfClass:[NSString class]] || !bid.length) continue;
				if (![name isKindOfClass:[NSString class]] || !name.length) name = bid;
				if (![type isKindOfClass:[NSString class]] || !type.length) type = @"User";
				if ([type isEqualToString:@"Hidden"] || [type isEqualToString:@"Internal"]) continue;

				HBAppRecord *rec = [[HBAppRecord alloc] init];
				rec.bundleId = bid;
				rec.name = name;
				rec.type = type;
				[records addObject:rec];
			}
		}
#pragma clang diagnostic pop
	}
	[records sortUsingComparator:^NSComparisonResult(HBAppRecord *a, HBAppRecord *b) {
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
	// 未安装或系统组件：取最后一段做可读名字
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
