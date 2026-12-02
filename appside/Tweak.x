// HomeBackRing App 侧 4.0 — 配置闸门 + 3.19 稳定返回链
// 顺序：键盘 → 关最上层模态 → 点“返回类”控件 → 导航栈 pop → close 方法
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#include <string.h>
#import "HBConfig.h"

static void HBAppLog(NSString *fmt, ...) { (void)fmt; }

static BOOL gKbd = NO;
static NSTimeInterval gLastHandle = 0;
static __weak UIViewController *gLastPresented = nil;

static UIWindow *HBGetActiveKeyWindow(void) {
	UIApplication *app = [UIApplication sharedApplication];
	if (@available(iOS 13.0, *)) {
		for (UIScene *scene in app.connectedScenes) {
			if (![scene isKindOfClass:[UIWindowScene class]]) continue;
			if (scene.activationState != UISceneActivationStateForegroundActive) continue;
			for (UIWindow *w in ((UIWindowScene *)scene).windows) {
				if (w.isKeyWindow && !w.isHidden && w.alpha > 0.01) return w;
			}
		}
	}
	for (UIWindow *w in app.windows) {
		if (w.isKeyWindow && !w.isHidden && w.alpha > 0.01) return w;
	}
	return nil;
}

static NSArray<UIWindow *> *HBAllWindows(void) {
	UIApplication *app = [UIApplication sharedApplication];
	NSMutableArray *all = [NSMutableArray array];
	UIWindow *akw = HBGetActiveKeyWindow();
	if (akw) [all addObject:akw];
	for (UIWindow *w in app.windows) if (w && ![all containsObject:w]) [all addObject:w];
	for (UIScene *sc in app.connectedScenes) {
		if ([sc isKindOfClass:[UIWindowScene class]]) {
			for (UIWindow *w in ((UIWindowScene *)sc).windows) if (w && ![all containsObject:w]) [all addObject:w];
		}
	}
	[all sortUsingComparator:^NSComparisonResult(UIWindow *a, UIWindow *b) {
		if (a.hidden != b.hidden) return a.hidden ? NSOrderedDescending : NSOrderedAscending;
		if (a.windowLevel != b.windowLevel) return a.windowLevel > b.windowLevel ? NSOrderedAscending : NSOrderedDescending;
		return NSOrderedSame;
	}];
	return all;
}

static BOOL HBKeyboardOnScreen(void) {
	if (gKbd) return YES;
	for (UIWindow *w in HBAllWindows()) {
		NSString *c = NSStringFromClass([w class]);
		if ([c containsString:@"Keyboard"] && w.windowLevel > UIWindowLevelNormal) return YES;
	}
	return NO;
}

static BOOL HBIsOverlayVC(UIViewController *vc) {
	if (!vc) return YES;
	NSString *c = NSStringFromClass([vc class]);
	return [c containsString:@"UIEditingOverlay"] || [c containsString:@"TextEffects"] ||
	       [c containsString:@"UITextEffects"] || [c containsString:@"Keyboard"];
}

static UIViewController *HBVisibleChild(UIViewController *vc, int depth) {
	if (!vc || depth > 20) return vc;
	if (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed &&
	    !HBIsOverlayVC(vc.presentedViewController))
		return HBVisibleChild(vc.presentedViewController, depth + 1);
	if ([vc isKindOfClass:[UINavigationController class]]) {
		UIViewController *top = ((UINavigationController *)vc).visibleViewController;
		if (top) return HBVisibleChild(top, depth + 1);
	}
	if ([vc isKindOfClass:[UITabBarController class]]) {
		UIViewController *selected = ((UITabBarController *)vc).selectedViewController;
		if (selected) return HBVisibleChild(selected, depth + 1);
	}
	for (UIViewController *child in [vc.childViewControllers reverseObjectEnumerator]) {
		if (child.viewIfLoaded.window && !child.viewIfLoaded.hidden)
			return HBVisibleChild(child, depth + 1);
	}
	return vc;
}

static UIViewController *HBTopPresented(void) {
	for (UIWindow *w in HBAllWindows()) {
		if (!w || w.hidden || w.alpha < 0.01 || !w.rootViewController) continue;
		UIViewController *top = HBVisibleChild(w.rootViewController, 0);
		if (HBIsOverlayVC(top)) continue;
		if (top && top != w.rootViewController) return top;
	}
	return nil;
}

static BOOL HBMatchedBackAction(SEL action) {
	if (!action) return NO;
	const char *n = sel_getName(action);
	if (!n) return NO;
	return strstr(n, "back") || strstr(n, "Back") || strstr(n, "pop") || strstr(n, "Pop") ||
	       strstr(n, "dismiss") || strstr(n, "close") || strstr(n, "Close") || strstr(n, "cancel");
}

// 只点“返回语义”的控件，避免误触导出/分享等
static BOOL HBTapBackControl(void) {
	UIApplication *app = [UIApplication sharedApplication];
	NSMutableArray *stack = [NSMutableArray array];
	for (UIWindow *w in HBAllWindows()) {
		if (w.hidden || w.alpha < 0.01) continue;
		[stack addObject:w];   // 从 window 本身开始，覆盖直接挂在 window 上的浮层
	}
	while (stack.count) {
		UIView *v = stack.lastObject;
		[stack removeLastObject];
		if (v.hidden || v.alpha < 0.01 || v.userInteractionEnabled == NO) continue;
		if ([v isKindOfClass:[UINavigationBar class]]) {
			UINavigationItem *item = ((UINavigationBar *)v).topItem;
			UIBarButtonItem *cands[] = { item.leftBarButtonItem, item.backBarButtonItem };
			for (int i = 0; i < 2; i++) {
				UIBarButtonItem *b = cands[i];
				if (b && b.target && b.action && HBMatchedBackAction(b.action)) {
					[app sendAction:b.action to:b.target from:b forEvent:nil];
					return YES;
				}
			}
		}
		NSString *label = (v.accessibilityLabel ?: @"");
		NSString *low = label.lowercaseString;
		NSString *identifier = (v.accessibilityIdentifier ?: @"").lowercaseString;
		BOOL closeLabel = [label containsString:@"返回"] || [label containsString:@"关闭"] ||
			[low containsString:@"back"] || [low containsString:@"close"] ||
			[identifier containsString:@"back"] || [identifier containsString:@"close"] ||
			[identifier containsString:@"dismiss"];
		BOOL isBackBtn = [label isEqualToString:@"返回"] || [low isEqualToString:@"back"];
		if (closeLabel && [v isKindOfClass:[UIControl class]]) {
			CGRect f = [v convertRect:v.bounds toView:v.window];
			BOOL nearTop = (f.origin.y >= -10 && f.origin.y <= 140);
			HBAppLog(@"ctrl %@ label=%@ y=%.0f nearTop=%d", NSStringFromClass([v class]), label, f.origin.y, nearTop ? 1 : 0);
			// 只点顶部导航区的按钮，避免误点聊天工具栏里的“关闭/取消”
			if (nearTop || isBackBtn) {
				[(UIControl *)v sendActionsForControlEvents:UIControlEventTouchUpInside];
				return YES;
			}
		}
		for (UIView *sub in [v.subviews reverseObjectEnumerator]) [stack addObject:sub];
	}
	return NO;
}

static BOOL HBCloseSelectors(UIViewController *vc) {
	if (!vc) return NO;
	NSArray *sels = @[ @"close", @"dismiss", @"hide", @"closeAnimated:", @"dismissAnimated:" ];
	for (NSString *s in sels) {
		SEL sel = NSSelectorFromString(s);
		if ([vc respondsToSelector:sel]) {
			((void (*)(id, SEL))objc_msgSend)(vc, sel);
			return YES;
		}
	}
	return NO;
}

static BOOL HBPopNavChain(UIViewController *vc) {
	UIViewController *cur = vc;
	for (int guard = 0; cur && guard < 12; guard++) {
		UINavigationController *nav = nil;
		if ([cur isKindOfClass:[UINavigationController class]]) nav = (UINavigationController *)cur;
		else nav = cur.navigationController;
		if (nav && nav.viewControllers.count > 1) {
			HBAppLog(@"-> pop nav %@ count=%lu top=%@", NSStringFromClass([nav class]),
			         (unsigned long)nav.viewControllers.count,
			         NSStringFromClass([nav.topViewController class]));
			[nav popViewControllerAnimated:YES];
			return YES;
		}
		UIViewController *next = cur.parentViewController ?: cur.presentingViewController;
		if (next == cur) break;
		cur = next;
	}
	return NO;
}

// 在可见窗口里找“全屏且带 UITapGestureRecognizer”的视图（酷安看图浮层）



static SEL HBGestureAction(UIGestureRecognizer *gr, id *outTarget) {
	id targetsObj = nil;
	@try { targetsObj = [gr valueForKey:@"_targets"]; } @catch (NSException *e) { return NULL; }
	if (![targetsObj isKindOfClass:[NSArray class]]) return NULL;
	for (id t in (NSArray *)targetsObj) {
		id target = nil;
		@try { target = [t valueForKey:@"_target"]; } @catch (NSException *e) { continue; }
		Ivar iv = class_getInstanceVariable(object_getClass(t), "_action");
		if (!iv || !target) continue;
		SEL sel = *(SEL *)((char *)(__bridge void *)t + ivar_getOffset(iv));
		if (sel) { *outTarget = target; return sel; }
	}
	return NULL;
}

static BOOL HBLooksSystemView(UIView *v) {
	NSString *c = NSStringFromClass([v class]);
	return [c hasPrefix:@"UI"] || [c hasPrefix:@"_UI"] ||
	       [c containsString:@"InputSet"] || [c containsString:@"TextEffects"] ||
	       [c containsString:@"Keyboard"] || [c containsString:@"TransitionView"];
}

static BOOL HBIsImageBrowserLike(UIView *v, SEL action) {
	NSString *c = NSStringFromClass([v class]).lowercaseString;
	BOOL media = [c containsString:@"image"] || [c containsString:@"photo"] ||
	             [c containsString:@"picture"] || [c containsString:@"gallery"] ||
	             [c containsString:@"media"] || [c containsString:@"album"];
	BOOL viewer = [c containsString:@"browser"] || [c containsString:@"viewer"] ||
	              [c containsString:@"browse"] || [c containsString:@"preview"] ||
	              [c containsString:@"display"] || [c containsString:@"photo"] ||
	              [c containsString:@"album"];
	if (media && viewer) return YES;
	if (action) {
		const char *n = sel_getName(action);
		if (n) {
			NSString *a = [NSString stringWithUTF8String:n].lowercaseString;
			if ([a containsString:@"tapsingle"] || [a containsString:@"taptosingle"] ||
			    [a containsString:@"taptoclose"]) return YES;
		}
	}
	return NO;
}

static BOOL HBTriggerAppTapGesture(void) {
	for (UIWindow *w in HBAllWindows()) {
		if (w.hidden || w.alpha < 0.01) continue;
		CGSize ws = w.bounds.size;
		UIView *best = nil;
		NSMutableArray *stack = [NSMutableArray arrayWithObject:w];
		int guard = 0;
		while (stack.count && guard++ < 5000) {
			UIView *v = stack.lastObject; [stack removeLastObject];
			if (!v.hidden && v.alpha > 0.5 && v.window == w && v.gestureRecognizers.count) {
				BOOL fs = (v.frame.size.width >= ws.width - 1 && v.frame.size.height >= ws.height - 1);
				if (fs && !HBLooksSystemView(v)) {
					for (UIGestureRecognizer *gr in v.gestureRecognizers) {
						if ([gr isKindOfClass:[UITapGestureRecognizer class]] && gr.enabled) { best = v; break; }
					}
				}
			}
			for (UIView *sub in [v.subviews reverseObjectEnumerator]) [stack addObject:sub];
		}
		if (!best) continue;
		for (UIGestureRecognizer *gr in best.gestureRecognizers) {
			if (![gr isKindOfClass:[UITapGestureRecognizer class]]) continue;
			id target = nil;
			SEL sel = HBGestureAction(gr, &target);
			BOOL ok = HBIsImageBrowserLike(best, sel) || (target && HBIsImageBrowserLike(best, NULL));
			HBAppLog(@"tap gr on %@ target=%@ sel=%s ok=%d", NSStringFromClass([best class]),
			         target ? NSStringFromClass([target class]) : @"nil",
			         sel ? sel_getName(sel) : "NULL", ok ? 1 : 0);
			if (ok && target && sel) {
				((void (*)(id, SEL, id))objc_msgSend)(target, sel, gr);
				return YES;
			}
		}
	}
	return NO;
}

// 兜底 C：可见控制器的 presented 直接 dismiss
static BOOL HBFallbackDirectPresented(UIViewController *vc) {
	UIViewController *p = vc.presentedViewController;
	if (!p || p.isBeingDismissed || HBIsOverlayVC(p)) return NO;
	HBAppLog(@"fallback direct presented %@", NSStringFromClass([p class]));
	[p dismissViewControllerAnimated:YES completion:nil];
	return YES;
}

#pragma mark - 4.0 配置闸门 / 页面识别 / 诊断

// pageKey：取「可见控制器 + 导航容器 + presented + keyWindow」类名，供页面级规则做子串匹配
static NSString *HBPageKeyFor(UIWindow *kw, UIViewController *visTop) {
	NSMutableArray *parts = [NSMutableArray array];
	[parts addObject:visTop ? NSStringFromClass([visTop class]) : @"nil"];
	UINavigationController *nav = visTop.navigationController;
	[parts addObject:nav ? NSStringFromClass([nav class]) : @"-"];
	UIViewController *pres = visTop.presentedViewController;
	[parts addObject:pres ? NSStringFromClass([pres class]) : @"-"];
	[parts addObject:kw ? NSStringFromClass([kw class]) : @"-"];
	return [parts componentsJoinedByString:@"|"];
}

static void HBRecord(NSString *bid, NSString *pageKey, HBAppMode mode, NSString *step) {
	HBConfig *cfg = [HBConfig sharedConfig];
	if (!cfg.diagnosticsEnabled) return;
	[HBDiagnostics recordEvent:@{
		@"b": bid ?: @"?",
		@"pg": pageKey ?: @"-",
		@"m": HBStringFromAppMode(mode),
		@"r": step ?: @"none",
	}];
}

// 3.19 通用策略原样保留，仅按配置给三个启发式步骤加开关
static NSString *HBPerformGeneric(UIWindow *kw, UIViewController *visTop, UIViewController *pres,
                                  BOOL systemApp, HBConfig *cfg, NSString *bid) {
	UINavigationController *visNav = visTop.navigationController;
	HBAppLog(@"req %@ kw=%@ visTop=%@ visNav=%@(%lu) pres=%@",
	        bid,
	        kw ? NSStringFromClass([kw class]) : @"nil",
	        visTop ? NSStringFromClass([visTop class]) : @"nil",
	        visNav ? NSStringFromClass([visNav class]) : @"nil",
	        visNav ? (unsigned long)visNav.viewControllers.count : 0UL,
	        pres ? NSStringFromClass([pres class]) : @"nil");
	// 微信/QQ 的图片查看器是“被 present 的导航容器”，直接关容器最可靠
	if ([cfg adapterEnabled:HBAdapterModal forBundle:bid] &&
	    visNav && visNav.presentingViewController && !visNav.isBeingDismissed &&
	    !HBIsOverlayVC(visNav)) {
		HBAppLog(@"-> dismiss modal nav %@", NSStringFromClass([visNav class]));
		[visNav.presentingViewController dismissViewControllerAnimated:YES completion:nil];
		return @"modal-nav-dismiss";
	}
	// 通用：全屏看图浮层（酷安/朋友圈等）——点一下关闭
	if (systemApp) {
		HBAppLog(@"system app: pop only");
		if (HBPopNavChain(visTop)) { HBAppLog(@"-> pop(nav chain)"); return @"native-pop"; }
		HBAppLog(@"-> none(system)");
		return nil;
	}
	if ([cfg adapterEnabled:HBAdapterImageTap forBundle:bid] && HBTriggerAppTapGesture()) {
		HBAppLog(@"-> generic image tap");
		return @"image-tap";
	}
	// 普通 presented 控制器（微信朋友圈看图 WCImageFullScreenViewController 这类不在导航容器里的）
	if (pres && pres.presentingViewController && !pres.isBeingDismissed && !HBIsOverlayVC(pres)) {
		HBAppLog(@"-> dismiss presented %@", NSStringFromClass([pres class]));
		[pres.presentingViewController dismissViewControllerAnimated:YES completion:nil];
		return @"presented-dismiss";
	}
	// 兜底优先于点控件：点错控件会消费掉请求
	if (visTop && HBFallbackDirectPresented(visTop)) { HBAppLog(@"-> fallback direct"); return @"fallback-direct"; }
	if ([cfg adapterEnabled:HBAdapterTopBarBack forBundle:bid] && HBTapBackControl()) {
		HBAppLog(@"-> tapped");
		return @"topbar-back";
	}
	if (pres && pres.presentingViewController && !pres.isBeingDismissed) {
		HBAppLog(@"-> dismiss %@", NSStringFromClass([pres class]));
		[pres.presentingViewController dismissViewControllerAnimated:YES completion:nil];
		return @"presented-dismiss-late";
	}
	// 最内层导航栈；不可 pop（count==1）时沿父链继续找（设置：通用页内层栈只有 1 层）
	if (HBPopNavChain(visTop)) return @"native-pop";
	if (pres && HBCloseSelectors(pres)) { HBAppLog(@"-> close pres"); return @"close-selector"; }
	HBAppLog(@"-> none");
	return nil;
}

static void HBHandle(void) {
	dispatch_async(dispatch_get_main_queue(), ^{
		NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
		if (now - gLastHandle < 0.6) return;          // 去抖，避免一次退多级
		gLastHandle = now;
		UIApplication *app = [UIApplication sharedApplication];
		if (!app || app.applicationState != UIApplicationStateActive) return;

		NSString *bid = [NSBundle mainBundle].bundleIdentifier ?: @"?";
		HBConfig *cfg = [HBConfig sharedConfig];
		if (!cfg.enabled) return;

		BOOL systemApp = [bid hasPrefix:@"com.apple."];
		UIWindow *kw = HBGetActiveKeyWindow();
		UIViewController *visTop = kw.rootViewController ? HBVisibleChild(kw.rootViewController, 0) : nil;
		NSString *pageKey = HBPageKeyFor(kw, visTop);
		HBAppMode mode = [cfg modeForBundle:bid pageKey:pageKey];

		if ([cfg isBlacklisted:bid]) {
			HBRecord(bid, pageKey, HBAppModeDisabled, @"blacklist");
			return;
		}
		if (mode == HBAppModeDisabled || mode == HBAppModeSafeStop) {
			HBRecord(bid, pageKey, mode, mode == HBAppModeDisabled ? @"disabled" : @"safe-stop");
			return;
		}
		if (HBKeyboardOnScreen()) {
			[app sendAction:@selector(resignFirstResponder) to:nil from:nil forEvent:nil];
			gKbd = NO;
			HBRecord(bid, pageKey, mode, @"keyboard");
			return;
		}

		UIViewController *pres = HBTopPresented();
		NSString *step = nil;
		if (mode == HBAppModeNativeOnly) {
			// 仅原生：只允许「收键盘 + pop 导航栈」，找不到就停
			step = HBPopNavChain(visTop) ? @"native-pop" : @"native-none";
		} else if (cfg.preferNative && HBPopNavChain(visTop)) {
			// 原生优先：导航栈 pop 成功就结束；不可 pop 时仍落到 3.19 通用链
			step = @"native-first-pop";
		} else {
			step = HBPerformGeneric(kw, visTop, pres, systemApp, cfg, bid);
		}
		step = step ?: @"none";
		HBRecord(bid, pageKey, mode, step);
		[HBDiagnostics log:@"%@ mode=%@ page=%@ -> %@", bid, HBStringFromAppMode(mode), pageKey, step];
	});
}

static void HBInstallPresentHook(void) {
	Class vc = objc_getClass("UIViewController");
	SEL sel = NSSelectorFromString(@"presentViewController:animated:completion:");
	Method m = class_getInstanceMethod(vc, sel);
	if (!m) return;
	IMP orig = method_getImplementation(m);
	const char *types = method_getTypeEncoding(m);
	class_replaceMethod(vc, sel, imp_implementationWithBlock(^(id self_, UIViewController *pvc, BOOL anim, id comp) {
		gLastPresented = pvc;
		((void (*)(id, SEL, id, BOOL, id))orig)(self_, sel, pvc, anim, comp);
	}), types);
}

static void HBCallback(CFNotificationCenterRef c, void *o, CFNotificationName n, const void *obj, CFDictionaryRef u) {
	HBHandle();
}

__attribute__((constructor)) static void HBInit(void) {
	@autoreleasepool {
		if (!NSClassFromString(@"UIApplication")) return;
		if ([[NSBundle mainBundle].bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
		[[NSNotificationCenter defaultCenter] addObserverForName:@"UIKeyboardWillShowNotification"
			object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) { gKbd = YES; }];
		[[NSNotificationCenter defaultCenter] addObserverForName:@"UIKeyboardWillHideNotification"
			object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) { gKbd = NO; }];
		HBInstallPresentHook();
		CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, HBCallback,
		                                CFSTR("com.dafeiyu.homeback.backreq"), NULL,
		                                CFNotificationSuspensionBehaviorDeliverImmediately);
	}
}
