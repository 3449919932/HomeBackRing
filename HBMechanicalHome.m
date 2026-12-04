// 机械式 Home 键识别：源自 HomeBackRing 1.0（iPad 6 真机探测）
// 短按(<0.20s) -> 触发返回；长按(>=0.20s) -> 回主页（拦 Siri）；按住>1.2s 强制回主页。
// 判定原则：按下即锁定，一次按压只判一次。
#import "HBMechanicalHome.h"
#import "HBDeviceInfo.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

static const double kHPLongThresholdSec = 0.20;
static const double kHPMaxHoldSec       = 1.20;
static const NSTimeInterval kHPDebounce = 0.60;

static BOOL gHPDown = NO;
static CFAbsoluteTime gHPDownAt = 0;
static NSInteger gHPDecision = 0; // 0=pending 1=back 2=home
static BOOL gHPLongFired = NO;
static NSTimeInterval gHPLastBack = 0;
static dispatch_source_t gHPTimer = nil;
static BOOL gHPHomeInProgress = NO;
static void (^gHPBackBlock)(void) = nil;

static void HBMechLog(NSString *fmt, ...) { (void)fmt; }

@implementation HBMechanicalHome

// 机型判定统一走 HBDeviceInfo（与功能自检页同一套白名单，避免两处不一致）。
+ (BOOL)deviceHasMechanicalHome {
	return [HBDeviceInfo hasMechanicalHome];
}

static void HPTriggerHome(void) {
	if (gHPHomeInProgress) return;
	gHPHomeInProgress = YES;
	UIApplication *sb = [UIApplication sharedApplication];
	BOOL called = NO;
	SEL s1 = sel_registerName("_simulateHomeButtonPressWithCompletion:");
	if (!called && [sb respondsToSelector:s1]) {
		((void (*)(id, SEL, id))objc_msgSend)(sb, s1, nil); called = YES;
	}
	SEL s2 = sel_registerName("_simulateHomeButtonPress");
	if (!called && [sb respondsToSelector:s2]) {
		((void (*)(id, SEL))objc_msgSend)(sb, s2); called = YES;
	}
	Class btn = objc_getClass("SBHomeHardwareButton");
	SEL sharedSel = sel_registerName("sharedInstance");
	id inst = (btn && [btn respondsToSelector:sharedSel]) ? ((id (*)(Class, SEL))objc_msgSend)(btn, sharedSel) : nil;
	SEL s3 = sel_registerName("doHome");
	if (!called && inst && [inst respondsToSelector:s3]) {
		((void (*)(id, SEL))objc_msgSend)(inst, s3); called = YES;
	}
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		gHPHomeInProgress = NO;
	});
}

static void HPCancelTimer(void) {
	if (gHPTimer) { dispatch_source_cancel(gHPTimer); gHPTimer = nil; }
}

static void HPStartTimer(void) {
	HPCancelTimer();
	gHPTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
	if (!gHPTimer) return;
	dispatch_source_set_timer(gHPTimer,
	    dispatch_walltime(NULL, (int64_t)(kHPMaxHoldSec * NSEC_PER_SEC)), DISPATCH_TIME_FOREVER, 0);
	dispatch_source_set_event_handler(gHPTimer, ^{
		if (gHPDown && gHPDecision == 0) { gHPDecision = 2; HPTriggerHome(); }
		HPCancelTimer();
	});
	dispatch_resume(gHPTimer);
}

// 锁屏时短按也进主页（机械 Home 键的原生预期：锁屏按一下点亮/进主屏）。
static BOOL HPDeviceLocked(void) {
	Class agg = objc_getClass("SBLockStateAggregator");
	if (agg && [agg respondsToSelector:@selector(sharedInstance)]) {
		id inst = ((id (*)(Class, SEL))objc_msgSend)(agg, @selector(sharedInstance));
		if (inst && [inst respondsToSelector:@selector(lockState)]) {
			NSInteger state = ((NSInteger (*)(id, SEL))objc_msgSend)(inst, @selector(lockState));
			return state != 0;
		}
	}
	// 兜底：SpringBoard 的 isLocked
	UIApplication *sb = [UIApplication sharedApplication];
	if ([sb respondsToSelector:@selector(isLocked)])
		return ((BOOL (*)(id, SEL))objc_msgSend)(sb, @selector(isLocked));
	return NO;
}

static void HPPostBack(void) {
	NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
	if (now - gHPLastBack < kHPDebounce) return;
	gHPLastBack = now;
	if (gHPBackBlock) gHPBackBlock();
}

static BOOL HPSuppressForUp(void) {
	if (!gHPDown) return NO;
	if (gHPDecision == 0) {
		double sec = CFAbsoluteTimeGetCurrent() - gHPDownAt;
		if (gHPLongFired || sec >= kHPLongThresholdSec || HPDeviceLocked()) {
			// 长按、Siri 或锁屏：走回主页，放行原生 up 回调
			gHPDecision = 2;
		} else {
			gHPDecision = 1;
			HPPostBack();
		}
		HPCancelTimer();
	}
	return (gHPDecision == 1); // 短按吃掉阻止回主页；长按/锁屏放行
}

// role: 0=按下锁定 1=松开判定 2=longPress(拦Siri)
static void HPInstallHook(Class cls, const char *selName, int role) {
	if (!cls) return;
	SEL sel = sel_registerName(selName);
	Method m = class_getInstanceMethod(cls, sel);
	if (!m) return;
	char *ret = method_copyReturnType(m);
	BOOL voidRet = (ret && strcmp(ret, "v") == 0);
	if (ret) free(ret);
	if (!voidRet) return;
	unsigned int nargs = method_getNumberOfArguments(m);
	if (nargs < 2 || nargs > 4) return;
	for (unsigned int i = 2; i < nargs; i++) {
		char *t = method_copyArgumentType(m, i);
		BOOL ok = (t && t[0] == '@');
		if (t) free(t);
		if (!ok) return;
	}
	IMP orig = method_getImplementation(m);
	const char *types = method_getTypeEncoding(m);
	if (!orig || !types) return;
	int capturedRole = role;
	BOOL (^shouldSuppress)(void) = ^{
		if (capturedRole == 0) {
			if (gHPHomeInProgress) return NO;
			gHPDown = YES;
			gHPDownAt = CFAbsoluteTimeGetCurrent();
			gHPDecision = 0;
			gHPLongFired = NO;
			HPStartTimer();
			return NO;
		}
		if (capturedRole == 2) { gHPLongFired = YES; return YES; }
		return HPSuppressForUp();
	};
	IMP imp = NULL;
	if (nargs == 2) {
		imp = imp_implementationWithBlock(^(id self_) {
			if (!shouldSuppress()) ((void (*)(id, SEL))orig)(self_, sel);
		});
	} else if (nargs == 3) {
		imp = imp_implementationWithBlock(^(id self_, id a) {
			if (!shouldSuppress()) ((void (*)(id, SEL, id))orig)(self_, sel, a);
		});
	} else if (nargs == 4) {
		imp = imp_implementationWithBlock(^(id self_, id a, id b) {
			if (!shouldSuppress()) ((void (*)(id, SEL, id, id))orig)(self_, sel, a, b);
		});
	}
	if (imp) class_replaceMethod(cls, sel, imp, types);
}

+ (void)installWithBackBlock:(void (^)(void))backBlock {
	gHPBackBlock = [backBlock copy];
	Class btn = objc_getClass("SBHomeHardwareButton");
	HPInstallHook(btn, "initialButtonDown:", 0);
	HPInstallHook(btn, "initialButtonUp:",   1);
	HPInstallHook(btn, "singlePressUp:",     1);
	HPInstallHook(btn, "_singlePressUp:",    1);
	HPInstallHook(btn, "longPress:",         2);
	HBMechLog(@"mechanical hooks installed");
}

@end
