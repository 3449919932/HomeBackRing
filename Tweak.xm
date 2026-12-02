// HomeBackRing 0.2 — 碰指纹环(金属环)=返回上一级
// ARC 干净版；只用 SpringBoard 侧实现（合成左边缘滑动），无 App 侧依赖。
// 手势框架复刻 DVirtualHome：整套替换 Home 键识别器，仲裁自洽。
//   单击=回主页  双击=多任务  长按=Reachability  点按后长按=Siri  碰环=返回
#include "DVirtualHomeInterfaces.h"
#import "HBConfig.h"
#import <dlfcn.h>
#include <mach/mach_time.h>
#include <unistd.h>

static void HBLog(NSString *fmt, ...) { (void)fmt; }

// ===== 返回请求（发 Darwin 通知给 App 侧处理） =====
static void hbPostBackRequest(void) {
	CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
	                                     CFSTR("com.dafeiyu.homeback.backreq"), NULL, NULL, true);
	HBLog(@"back request posted");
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
	if (![HBConfig sharedConfig].enabled) { HBLog(@"cancel: settings disabled"); return; }
	if (!hbCanBack()) { HBLog(@"cancel: no app/screen off"); return; }
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)),
	               dispatch_get_main_queue(), ^{
		if (hbPressDetected) { HBLog(@"cancel(late): press detected"); return; }
		if (![HBConfig sharedConfig].enabled) return;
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
	HBLog(@"before create vibration");
	[self createVibrationGestureRecognizerWithConfiguration:arg1];
	HBLog(@"recognizers created (vibration only)");
}

-(void)setGestureRecognizerConfiguration:(SBHomeHardwareButtonGestureRecognizerConfiguration *)arg1 {
	%orig(arg1);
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


%ctor {
	HBLog(@"===== HomeBackRing 4.0 loaded =====");
	%init();
	(void)[HBConfig sharedConfig];   // 4.0：加载配置并注册 Darwin 热更新
	hbHookPressClasses();
	hbHookNativeActions();
	hbHookBiometricGuard();
}
