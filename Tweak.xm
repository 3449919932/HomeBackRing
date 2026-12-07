// HomeBackRing — 碰指纹环(金属环)=返回上一级
// SpringBoard 侧识别碰环，发 Darwin 通知给 App 侧执行返回。
// 手势框架复刻 DVirtualHome：整套替换 Home 键识别器，仲裁自洽。
//   单击=回主页  双击=多任务  长按=Reachability  点按后长按=Siri  碰环=返回
#include "DVirtualHomeInterfaces.h"
#import "HBMechanicalHome.h"
#import "HBConfig.h"
#import <dlfcn.h>
#include <mach/mach_time.h>
#include <unistd.h>

static void HBLog(NSString *fmt, ...) { (void)fmt; }

// Home 键识别模式：0=自动识别 1=强制机械按压 2=强制碰环轻触
static BOOL gUseMechanical = NO;

static NSInteger hbDetectMode(void) {
	CFPropertyListRef raw = CFPreferencesCopyAppValue(CFSTR("DetectMode"),
	                                                  CFSTR("com.dafeiyu.homebackring"));
	NSInteger value = raw ? [(__bridge id)raw integerValue] : 0;
	if (raw) CFRelease(raw);
	if (value < 0 || value > 2) value = 0;
	return value;
}

static BOOL hbResolveUseMechanical(void) {
	NSInteger mode = hbDetectMode();
	if (mode == 1) return YES;
	if (mode == 2) return NO;
	return [HBMechanicalHome deviceHasMechanicalHome]; // 自动：运行时探测
}

// SpringBoard 侧也写一条诊断事件：用来区分「碰环没识别」和「App 侧没收到通知」。
static void HBWriteDiagEventFromSB(NSString *stage, NSString *detail) {
	CFPropertyListRef diag = CFPreferencesCopyAppValue(CFSTR("Diagnostics"), CFSTR("com.dafeiyu.homebackring"));
	BOOL enabled = diag ? [(__bridge id)diag boolValue] : NO;
	if (diag) CFRelease(diag);
	if (!enabled) return;

	CFStringRef domain = CFSTR("com.dafeiyu.homebackring.diag");
	CFPreferencesAppSynchronize(domain);
	NSMutableArray *events = [NSMutableArray array];
	CFPropertyListRef raw = CFPreferencesCopyAppValue(CFSTR("Events"), domain);
	if (raw) {
		if ([(__bridge id)raw isKindOfClass:[NSArray class]]) [events addObjectsFromArray:(__bridge NSArray *)raw];
		CFRelease(raw);
	}
	static NSDateFormatter *fmt = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		fmt = [[NSDateFormatter alloc] init];
		fmt.dateFormat = @"MM-dd HH:mm:ss";
	});
	[events addObject:@{
		@"t" : [fmt stringFromDate:[NSDate date]],
		@"b" : detail ?: @"?",
		@"m" : stage ?: @"sb-event",
		@"r" : @"SpringBoard 发出",
		@"pg" : @"SpringBoard"
	}];
	while (events.count > 60) [events removeObjectAtIndex:0];
	NSArray *snapshot = events.copy;
	CFPreferencesSetAppValue(CFSTR("Events"), (__bridge CFPropertyListRef)snapshot, domain);
	CFPreferencesAppSynchronize(domain);
}

// 「小黑屋」开关是否关闭：SB 能正常读全局偏好，结果编码进通知名发给 App。
static BOOL hbSpecialOffForBundle(NSString *bid) {
	if (!HBIsSpecialAppBundle(bid)) return NO;
	CFPreferencesAppSynchronize(CFSTR("com.dafeiyu.homebackring"));
	CFPropertyListRef raw = CFPreferencesCopyAppValue(CFSTR("Apps"),
	                                                 CFSTR("com.dafeiyu.homebackring"));
	if (!raw) return NO;
	NSDictionary *apps = (__bridge NSDictionary *)raw;
	BOOL off = NO;
	NSDictionary *profile = [apps isKindOfClass:[NSDictionary class]] ? apps[bid] : nil;
	id special = [profile isKindOfClass:[NSDictionary class]] ? profile[@"Special"] : nil;
	if (!special) {
		// 配置页可能用清单里的默认 bid（例如 com.xingin.discover）
		NSDictionary *p = HBSpecialAppProfileForBundle(bid);
		NSString *configBid = p[@"bid"];
		NSDictionary *p2 = [apps isKindOfClass:[NSDictionary class]] ? apps[configBid] : nil;
		special = [p2 isKindOfClass:[NSDictionary class]] ? p2[@"Special"] : nil;
	}
	if (special) off = ![special boolValue];
	CFRelease(raw);
	return off;
}

// ===== 返回请求（发 Darwin 通知给 App 侧处理） =====
// 返回震动：0=关 1=弱 2=中 3=强，强度对齐系统「主屏幕按钮触感反馈」1/2/3 三档。
// 在 SpringBoard 侧触发（App 侧沙盒里放不了触感），命中返回请求时振一次。
static void hbPlayBackVibration(void) {
	// 机械 Home 键设备按压时系统自带实体/触感反馈，叠加 AudioServices 震动会被覆盖或冲突，
	// 而且机械端本来就有物理手感，自定义震动没有意义。机械模式直接跳过，交给系统自带触感。
	if (gUseMechanical) { HBLog(@"skip vibration: mechanical home"); return; }
	NSInteger level = 0;
	CFPropertyListRef raw = CFPreferencesCopyAppValue(CFSTR("BackVibrate"),
	                                                  CFSTR("com.dafeiyu.homebackring"));
	if (raw) { level = [(__bridge id)raw integerValue]; CFRelease(raw); }
	if (level < 1 || level > 3) return;
	NSInteger dur[] = { 0, 12, 25, 45 };
	NSDictionary *vib = @{
		@"VibePattern" : @[ @YES, @(dur[level]), @NO, @(dur[level]) ],
		@"Intensity" : @(level == 1 ? 0.35 : (level == 2 ? 0.7 : 1.0))
	};
	AudioServicesPlaySystemSoundWithVibration(4095, nil, vib);
}

static void hbPostBackRequest(void) {
	NSString *frontmost = @"?";
	SpringBoard *sb = (SpringBoard *)[UIApplication sharedApplication];
	if ([sb respondsToSelector:@selector(_accessibilityFrontMostApplication)]) {
		id app = [sb _accessibilityFrontMostApplication];
		if ([app respondsToSelector:@selector(bundleIdentifier)])
			frontmost = [app bundleIdentifier] ?: @"?";
	}
	HBWriteDiagEventFromSB(@"sb-backreq", frontmost);
	// 4.0.23.48「小黑屋」开关可靠通道：
	// 沙盒 App 里 CFPreferences 会被重定向到自己的容器，读不到设置页写入的全局开关；
	// SB 能正常读全局偏好，因此把 XHS 的特殊适配关闭状态编码进通知名发过去。
	NSString *baseName = @"com.dafeiyu.homeback.backreq";
	if (hbSpecialOffForBundle(frontmost)) {
		baseName = @"com.dafeiyu.homeback.backreq.nospecial";
		HBLog(@"special off -> nospecial %@", frontmost);
	}
	// 4.5.1 定向通知：通知名带上目标 App 的 bundle id，只有该 App 注册了同名通知。
	// 解决辅助触控/输入法等被 com.apple.UIKit filter 注入的进程收到全局广播后抢答返回、
	// 在空壳页面上走兜底回主页的问题。frontmost 拿不到时回退裸名（兼容 + 窗口自检兜底）。
	NSString *notifName = baseName;
	if (frontmost.length && ![frontmost isEqualToString:@"?"]) {
		notifName = [baseName stringByAppendingFormat:@".%@", frontmost];
	}
	CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
	                                     (__bridge CFStringRef)notifName, NULL, NULL, true);
	hbPlayBackVibration();
	HBLog(@"back request posted %@", notifName);
}
// ===== 触感反馈（用于确认“碰环”是否被识别）=====

// ===== 碰环检测 =====
static BOOL isLongPressGestureActive = NO;
static BOOL hbPressDetected = NO;
static BOOL gBiometricActive = NO;

static BOOL hbCanBack(void) {
	SpringBoard *sb = (SpringBoard *)[UIApplication sharedApplication];
	id app = nil;
	if ([sb respondsToSelector:@selector(_accessibilityFrontMostApplication)])
		app = [sb _accessibilityFrontMostApplication];
	if (app == nil) return NO;
	if ([%c(SBBacklightController) respondsToSelector:@selector(screenIsOn)]) {
		if (![[%c(SBBacklightController) sharedInstance] screenIsOn]) return NO;
	}
	return YES;
}

static BOOL hbTouchActive = NO;

static void hbTouchBegan(void) {
	if (gBiometricActive) { HBLog(@"skip: biometric active"); return; }
	SpringBoard *sb0 = (SpringBoard *)[UIApplication sharedApplication];
	id app0 = [sb0 respondsToSelector:@selector(_accessibilityFrontMostApplication)] ? [sb0 _accessibilityFrontMostApplication] : nil;
	HBLog(@"touch began app=%@", app0 ? NSStringFromClass([app0 class]) : @"nil");
	hbTouchActive = YES;
	hbPressDetected = NO;
}

static void hbTouchEnded(void) {
	if (gBiometricActive) { HBLog(@"cancel: biometric active"); return; }
	if (!hbTouchActive) return;
	hbTouchActive = NO;
	HBLog(@"touch ended press=%d", hbPressDetected ? 1 : 0);
	if (hbPressDetected) { HBLog(@"cancel: it was a press"); return; }
	if (!hbCanBack()) { HBLog(@"cancel: no app/screen off"); return; }
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)),
	               dispatch_get_main_queue(), ^{
		if (hbPressDetected) { HBLog(@"cancel(late): press detected"); return; }
		if (!hbCanBack()) return;
		HBLog(@"touch-only release -> BACK");
		hbPostBackRequest();
	});
}

// Home 键识别器是 UIHBClickGestureRecognizer / UIHBLongClickGestureRecognizer 的实现，
// 基类 hook 抓不到，必须直接 hook 这两个子类

// 原生 Home 手势（运行时 hook，避免 Logos 的 %orig 警告）
static void hbHookNativeActions(void) {
	Class cls = objc_getClass("SBHomeHardwareButton");
	if (!cls) return;
	const char *sels[] = {"singlePressUp:", "_singlePressUp:", "acceleratedSinglePressUp:",
	                      "doublePressUp:", "longPress:"};
	for (int i = 0; i < 5; i++) {
		SEL sel = sel_registerName(sels[i]);
		Method m = class_getInstanceMethod(cls, sel);
		if (!m) { HBLog(@"native hook MISS %s", sels[i]); continue; }
		IMP orig = method_getImplementation(m);
		const char *types = method_getTypeEncoding(m);
		const char *sname = sels[i];
		IMP imp = imp_implementationWithBlock(^(id self_, id arg) {
			hbPressDetected = YES;
			HBLog(@"native gesture %s", sname);
			if (orig) ((void (*)(id, SEL, id))orig)(self_, sel, arg);
		});
		class_replaceMethod(cls, sel, imp, types);
		HBLog(@"native hook OK %s", sels[i]);
	}
}


// 指纹认证/支付期间不动作（DVirtualHome 同款思路）
static void hbHookBiometricGuard(void) {
	Class cls = objc_getClass("_SBTransientOverlayPresentedEntity");
	if (!cls) { HBLog(@"biometric guard: class missing"); return; }
	SEL sel = sel_registerName("setDisableAutoUnlockAssertion:");
	Method m = class_getInstanceMethod(cls, sel);
	if (!m) { HBLog(@"biometric guard: method missing"); return; }
	IMP orig = method_getImplementation(m);
	const char *types = method_getTypeEncoding(m);
	IMP imp = imp_implementationWithBlock(^(id self_, id arg) {
		gBiometricActive = (arg != nil);
		HBLog(@"biometric active=%d", gBiometricActive ? 1 : 0);
		if (orig) ((void (*)(id, SEL, id))orig)(self_, sel, arg);
	});
	class_replaceMethod(cls, sel, imp, types);
	HBLog(@"biometric guard hooked");
}

static void hbHookPressClasses(void) {
	const char *names[] = {"UIHBClickGestureRecognizer", "UIHBLongClickGestureRecognizer", "UIGestureRecognizer"};
	for (int i = 0; i < 3; i++) {
		Class cls = objc_getClass(names[i]);
		if (!cls) continue;
		SEL sel = sel_registerName("pressesBegan:withEvent:");
		Method m = class_getInstanceMethod(cls, sel);
		if (!m) continue;
		IMP orig = method_getImplementation(m);
		const char *types = method_getTypeEncoding(m);
		IMP imp = imp_implementationWithBlock(^(id self_, NSSet *presses, id event) {
			hbPressDetected = YES;
			HBLog(@"pressesBegan on %s", class_getName(object_getClass(self_)));
			if (orig) ((void (*)(id, SEL, id, id))orig)(self_, sel, presses, event);
		});
		class_replaceMethod(cls, sel, imp, types);
		HBLog(@"press hook: %s", names[i]);
	}
}

// ===== 手势识别器（整套替换） =====
static inline void ResetGestureRecognizers(SBHomeHardwareButtonGestureRecognizerConfiguration *configuration) {
	UIHBClickGestureRecognizer *_singleTapGestureRecognizer = configuration.singleTapGestureRecognizer;
	UILongPressGestureRecognizer *_longTapGestureRecognizer = configuration.longTapGestureRecognizer;
	SBHBDoubleTapUpGestureRecognizer *_doubleTapUpGestureRecognizer = [configuration doubleTapUpGestureRecognizer];
	UILongPressGestureRecognizer *_tapAndHoldTapGestureRecognizer = configuration.tapAndHoldTapGestureRecognizer;
	_singleTapGestureRecognizer.enabled = NO; _singleTapGestureRecognizer.enabled = YES;
	_longTapGestureRecognizer.enabled = NO; _longTapGestureRecognizer.enabled = YES;
	_doubleTapUpGestureRecognizer.enabled = NO; _doubleTapUpGestureRecognizer.enabled = YES;
	_tapAndHoldTapGestureRecognizer.enabled = NO; _tapAndHoldTapGestureRecognizer.enabled = YES;
}

%hook SBHomeHardwareButtonGestureRecognizerConfiguration
%property(strong,nonatomic) UIHBClickGestureRecognizer *singleTapGestureRecognizer;
%property(strong,nonatomic) UILongPressGestureRecognizer *longTapGestureRecognizer;
%property(strong,nonatomic) UILongPressGestureRecognizer *tapAndHoldTapGestureRecognizer;
%property(strong,nonatomic) UILongPressGestureRecognizer *vibrationGestureRecognizer;
%end

%hook SBHomeHardwareButton

-(void)doHome {
	SpringBoard *sb = (SpringBoard *)[UIApplication sharedApplication];
	if ([sb respondsToSelector:@selector(_simulateHomeButtonPress)]) [sb _simulateHomeButtonPress];
	else if ([sb respondsToSelector:@selector(_simulateHomeButtonPressWithCompletion:)]) [sb _simulateHomeButtonPressWithCompletion:nil];
}

-(void)doSwitcher {
	id topDisplay = [(SpringBoard *)[UIApplication sharedApplication] _accessibilityTopDisplay];
	if (topDisplay == nil) return;
	SBMainSwitcherViewController *vc = [%c(SBMainSwitcherViewController) sharedInstance];
	if ([vc respondsToSelector:@selector(toggleSwitcherNoninteractively)]) [vc toggleSwitcherNoninteractively];
	else if ([vc respondsToSelector:@selector(toggleSwitcherNoninteractivelyWithSource:)]) [vc toggleSwitcherNoninteractivelyWithSource:1];
	else if ([vc respondsToSelector:@selector(toggleMainSwitcherNoninteractivelyWithSource:animated:)]) [vc toggleMainSwitcherNoninteractivelyWithSource:1 animated:YES];
}

-(void)doReachability {
	if (%c(SBReachabilityManager)) [[%c(SBReachabilityManager) sharedInstance] toggleReachability];
}

-(void)doSiri {
	if (!%c(SBAssistantController)) return;
	SBAssistantController *ac = [%c(SBAssistantController) sharedInstance];
	if ([%c(SBAssistantController) respondsToSelector:@selector(isAssistantVisible)] &&
	    [%c(SBAssistantController) isAssistantVisible]) {
		[ac dismissPluginForEvent:1];
	} else {
		[ac handleSiriButtonDownEventFromSource:1 activationEvent:1];
		[ac handleSiriButtonUpEventFromSource:1];
	}
}

%new
-(void)singleTapUp:(id)arg1 { [self doHome]; }
%new
-(void)doubleTapUp:(id)arg1 { [self doSwitcher]; }
%new
-(void)longTap:(UILongPressGestureRecognizer *)arg1 {
	if (arg1.state == UIGestureRecognizerStateBegan && !isLongPressGestureActive) {
		[self doReachability];
		ResetGestureRecognizers([self gestureRecognizerConfiguration]);
	}
	isLongPressGestureActive = YES;
}
%new
-(void)tapAndHold:(UILongPressGestureRecognizer *)arg1 {
	if (arg1.state == UIGestureRecognizerStateBegan) {
		[self doSiri];
		ResetGestureRecognizers([self gestureRecognizerConfiguration]);
	}
	isLongPressGestureActive = YES;
}
%new
-(void)vibrationTap:(UILongPressGestureRecognizer *)arg1 {
	isLongPressGestureActive = NO;
	long st = (long)arg1.state;
	HBLog(@"vibration state=%ld", st);
	if (st == (long)UIGestureRecognizerStateBegan) {
		hbTouchBegan();
	} else if (st == (long)UIGestureRecognizerStateEnded || st == (long)UIGestureRecognizerStateCancelled) {
		hbTouchEnded();
	}
}

%new
-(void)hbAdd:(UIGestureRecognizer *)g config:(SBHomeHardwareButtonGestureRecognizerConfiguration *)arg1 {
	SBSystemGestureManager *mgr = [arg1 systemGestureManager];
	id identity = nil;
	@try { identity = [mgr valueForKey:@"_displayIdentity"]; } @catch (NSException *e) { identity = nil; }
	if (%c(FBSystemGestureManager)) {
		FBSystemGestureManager *fb = [%c(FBSystemGestureManager) sharedInstance];
		if (identity && [fb respondsToSelector:@selector(addGestureRecognizer:toDisplayWithIdentity:)]) {
			HBLog(@"add via identity");
			[fb addGestureRecognizer:g toDisplayWithIdentity:identity];
		} else if ([fb respondsToSelector:@selector(addGestureRecognizer:toDisplay:)]) {
			HBLog(@"add via display");
			[fb addGestureRecognizer:g toDisplay:[mgr display]];
		} else {
			HBLog(@"add FAILED: no selector");
		}
	} else if (%c(_UISystemGestureManager) && identity) {
		[[%c(_UISystemGestureManager) sharedInstance] addGestureRecognizer:g toDisplayWithIdentity:identity];
		HBLog(@"add via _UISystemGestureManager");
	} else {
		HBLog(@"add FAILED: no manager");
	}
}

%new
-(void)createSingleTapGestureRecognizerWithConfiguration:(SBHomeHardwareButtonGestureRecognizerConfiguration *)arg1 {
	SBHBDoubleTapUpGestureRecognizer *dbl = [arg1 doubleTapUpGestureRecognizer];
	UIHBClickGestureRecognizer *g = [[%c(UIHBClickGestureRecognizer) alloc] initWithTarget:self action:@selector(singleTapUp:)];
	[g setDelegate:self];
	[g requireGestureRecognizerToFail:arg1.longTapGestureRecognizer];
	[g requireGestureRecognizerToFail:arg1.tapAndHoldTapGestureRecognizer];
	[g requireGestureRecognizerToFail:dbl];
	[g requireGestureRecognizerToFail:arg1.initialButtonDownGestureRecognizer];
	[g setAllowedPressTypes:[dbl allowedPressTypes]];
	[g setClickCount:1];
	[self hbAdd:g config:arg1];
	arg1.singleTapGestureRecognizer = g;
}

%new
-(void)createLongTapGestureRecognizerWithConfiguration:(SBHomeHardwareButtonGestureRecognizerConfiguration *)arg1 {
	SBHBDoubleTapUpGestureRecognizer *dbl = [arg1 doubleTapUpGestureRecognizer];
	UILongPressGestureRecognizer *g = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longTap:)];
	[g setDelegate:self];
	[g requireGestureRecognizerToFail:arg1.initialButtonDownGestureRecognizer];
	[g setNumberOfTapsRequired:0];
	[g setMinimumPressDuration:0.4];
	[g setAllowedPressTypes:[dbl allowedPressTypes]];
	[self hbAdd:g config:arg1];
	arg1.longTapGestureRecognizer = g;
}

%new
-(void)createTapAndHoldGestureRecognizerWithConfiguration:(SBHomeHardwareButtonGestureRecognizerConfiguration *)arg1 {
	SBHBDoubleTapUpGestureRecognizer *dbl = [arg1 doubleTapUpGestureRecognizer];
	UILongPressGestureRecognizer *g = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(tapAndHold:)];
	[g setDelegate:self];
	[g requireGestureRecognizerToFail:arg1.initialButtonDownGestureRecognizer];
	[g setNumberOfTapsRequired:1];
	[g setMinimumPressDuration:0.4];
	[g setAllowedPressTypes:[dbl allowedPressTypes]];
	[self hbAdd:g config:arg1];
	arg1.tapAndHoldTapGestureRecognizer = g;
}

%new
-(void)createVibrationGestureRecognizerWithConfiguration:(SBHomeHardwareButtonGestureRecognizerConfiguration *)arg1 {
	SBHBDoubleTapUpGestureRecognizer *dbl = [arg1 doubleTapUpGestureRecognizer];
	SBSystemGestureManager *mgr = [arg1 systemGestureManager];
	HBLog(@"create vibration dbl=%@ mgr=%@", dbl ? @"yes" : @"nil", mgr ? @"yes" : @"nil");
	NSArray *allowed = nil;
	if (dbl) { allowed = [dbl allowedPressTypes]; }
	if (!allowed || allowed.count == 0) allowed = @[@(101)];
	HBLog(@"allowed types=%@", allowed);
	UILongPressGestureRecognizer *g = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(vibrationTap:)];
	[g setDelegate:self];
	[g setNumberOfTapsRequired:0];
	[g setMinimumPressDuration:0];
	[g setAllowedPressTypes:allowed];
	[self hbAdd:g config:arg1];
	HBLog(@"vibration recognizer assigned");
	arg1.vibrationGestureRecognizer = g;
}

-(void)_createGestureRecognizersWithConfiguration:(SBHomeHardwareButtonGestureRecognizerConfiguration *)arg1 {
	%orig(arg1);
	if (gUseMechanical) { HBLog(@"mechanical mode: skip vibration recognizer"); return; }
	HBLog(@"before create vibration");
	[self createVibrationGestureRecognizerWithConfiguration:arg1];
	HBLog(@"recognizers created (vibration only)");
}

-(void)setGestureRecognizerConfiguration:(SBHomeHardwareButtonGestureRecognizerConfiguration *)arg1 {
	%orig(arg1);
	if (gUseMechanical) return;
	if (!arg1.vibrationGestureRecognizer) [self createVibrationGestureRecognizerWithConfiguration:arg1];
}

-(BOOL)gestureRecognizerShouldBegin:(id)arg1 { return %orig(arg1); }

-(BOOL)gestureRecognizer:(id)arg1 shouldRecognizeSimultaneouslyWithGestureRecognizer:(id)arg2 {
	SBHomeHardwareButtonGestureRecognizerConfiguration *cfg = [self gestureRecognizerConfiguration];
	if (arg1 == cfg.vibrationGestureRecognizer || arg2 == cfg.vibrationGestureRecognizer) return YES;
	if ((arg1 == cfg.singleTapGestureRecognizer && arg2 == cfg.longTapGestureRecognizer) ||
	    (arg1 == cfg.longTapGestureRecognizer && arg2 == cfg.singleTapGestureRecognizer)) return YES;
	if ((arg1 == [cfg doubleTapUpGestureRecognizer] && arg2 == cfg.tapAndHoldTapGestureRecognizer) ||
	    (arg2 == [cfg doubleTapUpGestureRecognizer] && arg1 == cfg.tapAndHoldTapGestureRecognizer)) return YES;
	return %orig(arg1, arg2);
}
%end


static void hbRespringCallback(CFNotificationCenterRef c, void *o, CFNotificationName name, const void *obj, CFDictionaryRef u) {
	// 退出 SpringBoard，launchd 会用新 dylib 重启它（= respring）
	exit(0);
}

// App 侧沙盒写不了诊断域，通过 Darwin 通知回传关键节点，由 SB 写入报告。
static NSString *hbFrontBid(void) {
	SpringBoard *sb = (SpringBoard *)[UIApplication sharedApplication];
	id app = [sb respondsToSelector:@selector(_accessibilityFrontMostApplication)] ? [sb _accessibilityFrontMostApplication] : nil;
	return (app && [app respondsToSelector:@selector(bundleIdentifier)]) ? ([app bundleIdentifier] ?: @"?") : @"?";
}
static void hbAppInjectedCB(CFNotificationCenterRef c, void *o, CFNotificationName n, const void *obj, CFDictionaryRef u) {
	HBWriteDiagEventFromSB(@"app-injected", [NSString stringWithFormat:@"已注入 %@", hbFrontBid()]);
}
static void hbAppGotReqCB(CFNotificationCenterRef c, void *o, CFNotificationName n, const void *obj, CFDictionaryRef u) {
	HBWriteDiagEventFromSB(@"app-gotreq", [NSString stringWithFormat:@"收到请求 %@", hbFrontBid()]);
}
static void hbAppXHitCB(CFNotificationCenterRef c, void *o, CFNotificationName n, const void *obj, CFDictionaryRef u) {
	HBWriteDiagEventFromSB(@"app-xhit", [NSString stringWithFormat:@"找到并点X %@", hbFrontBid()]);
}
static void hbAppXLowCB(CFNotificationCenterRef c, void *o, CFNotificationName n, const void *obj, CFDictionaryRef u) {
	HBWriteDiagEventFromSB(@"app-xlow", [NSString stringWithFormat:@"X候选分数不足 %@", hbFrontBid()]);
}
%ctor {
	CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
	                                (CFNotificationCallback)hbRespringCallback,
	                                CFSTR("com.dafeiyu.homebackring.respring"), NULL,
	                                CFNotificationSuspensionBehaviorDeliverImmediately);
	CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
	                                (CFNotificationCallback)hbAppInjectedCB,
	                                CFSTR("com.dafeiyu.hb.app-injected"), NULL,
	                                CFNotificationSuspensionBehaviorDeliverImmediately);
	CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
	                                (CFNotificationCallback)hbAppGotReqCB,
	                                CFSTR("com.dafeiyu.hb.app-gotreq"), NULL,
	                                CFNotificationSuspensionBehaviorDeliverImmediately);
	CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
	                                (CFNotificationCallback)hbAppXHitCB,
	                                CFSTR("com.dafeiyu.hb.app-xhit"), NULL,
	                                CFNotificationSuspensionBehaviorDeliverImmediately);
	CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
	                                (CFNotificationCallback)hbAppXLowCB,
	                                CFSTR("com.dafeiyu.hb.app-xlow"), NULL,
	                                CFNotificationSuspensionBehaviorDeliverImmediately);
	HBLog(@"===== HomeBackRing 4.0 loaded =====");
	gUseMechanical = hbResolveUseMechanical();
	%init();
	hbHookBiometricGuard();
	if (gUseMechanical) {
		// 机械方案：只装机械按压识别，短按走 hbPostBackRequest（4.0 App 侧返回链）
		HBLog(@"=== MECHANICAL HOME mode ===");
		[HBMechanicalHome installWithBackBlock:^{ hbPostBackRequest(); }];
	} else {
		// 碰环方案：振动识别器 + press/native hook（原 4.0 逻辑）
		HBLog(@"=== RING TOUCH mode ===");
		hbHookPressClasses();
		hbHookNativeActions();
	}
}
