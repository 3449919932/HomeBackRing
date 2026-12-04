// HomeBackRing App 侧 3.0 — 稳定版（无调试日志）
// 顺序：键盘 → 关最上层模态 → 点“返回类”控件 → 导航栈 pop → close 方法
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <LocalAuthentication/LAContext.h>
#include <string.h>

static void HBAppLog(NSString *fmt, ...) { (void)fmt; }
static void HBPostStage(NSString *stage) { (void)stage; }

static BOOL gKbd = NO;
static NSTimeInterval gAuthUntil = 0;
static NSTimeInterval gLastHandle = 0;
static NSInteger gBackFailCount __attribute__((unused)) = 0;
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
static void HBCollectCommentVC(UIViewController *vc, NSMutableArray *panels) {
	if (!vc) return;
	NSString *c = NSStringFromClass([vc class]).lowercaseString;
	if ([c containsString:@"comment"] && vc.isViewLoaded && vc.view.window) [panels addObject:vc.view];
	for (UIViewController *child in vc.childViewControllers) HBCollectCommentVC(child, panels);
}

static BOOL HBCommentPanelClose(UIWindow *kw, UIViewController *visTop, UIViewController *pres) {
	if (!kw) return NO;
	// 面板来源 1：控制器类名含 Comment（抖音的 CommentContainerInnerViewController）→ 直接用它/其子控制器的 view
	NSMutableArray *panels = [NSMutableArray array];
	HBCollectCommentVC(visTop, panels);
	HBCollectCommentVC(pres, panels);
	// 面板来源 2：窗口里类名含 comment 的视图
	NSMutableArray *st0 = [NSMutableArray arrayWithObject:kw];
	int g0 = 0;
	while (st0.count && g0++ < 10000) {
		UIView *v = st0.lastObject; [st0 removeLastObject];
		if (v.hidden || v.alpha < 0.01 || !v.window) continue;
		NSString *cls = NSStringFromClass([v class]).lowercaseString;
		if ([cls containsString:@"comment"] && ![panels containsObject:v]) [panels addObject:v];
		for (UIView *sub in [v.subviews reverseObjectEnumerator]) [st0 addObject:sub];
	}
	if (!panels.count) { return NO; }
	for (UIView *panel in panels) {
		CGRect pb = [panel convertRect:panel.bounds toView:kw];
		if (pb.size.height < 20) continue;
		// 第一轮：关闭语义控件
		NSMutableArray *cand = [NSMutableArray arrayWithObject:panel];
		int g = 0;
		while (cand.count && g++ < 8000) {
			UIView *v = cand.lastObject; [cand removeLastObject];
			if (v.hidden || v.alpha < 0.01) continue;
			NSString *label = (v.accessibilityLabel ?: @"");
			NSString *low = label.lowercaseString;
			NSString *ident = (v.accessibilityIdentifier ?: @"").lowercaseString;
			BOOL closeLike = [label containsString:@"关闭"] || [label containsString:@"取消"] ||
			                 [low containsString:@"close"] || [low containsString:@"cancel"] ||
			                 [ident containsString:@"close"];
			if (closeLike) {
				CGRect cf = [v convertRect:v.bounds toView:panel];
				BOOL top = (CGRectGetMinY(cf) >= -10 && CGRectGetMinY(cf) <= 160);
				BOOL right = (CGRectGetMidX(cf) >= panel.bounds.size.width * 0.55);
				if (top && right) {
					HBPostStage(@"panel-hit");
					if ([v isKindOfClass:[UIControl class]]) {
						[(UIControl *)v sendActionsForControlEvents:UIControlEventTouchUpInside];
						return YES;
					}
					if ([v respondsToSelector:NSSelectorFromString(@"accessibilityActivate")] &&
					    [(id)v accessibilityActivate]) return YES;
				}
			}
			for (UIView *sub in [v.subviews reverseObjectEnumerator]) [cand addObject:sub];
		}
		// 第二轮：面板顶部右侧任意 UIControl（X 可能没有 label）
		cand = [NSMutableArray arrayWithObject:panel];
		g = 0;
		while (cand.count && g++ < 8000) {
			UIView *v = cand.lastObject; [cand removeLastObject];
			if (v.hidden || v.alpha < 0.01 || !v.window) continue;
			if ([v isKindOfClass:[UIControl class]]) {
				CGRect cf = [v convertRect:v.bounds toView:panel];
				BOOL top = (CGRectGetMinY(cf) >= -20 && CGRectGetMinY(cf) <= 160);
				BOOL right = (CGRectGetMidX(cf) >= panel.bounds.size.width * 0.55);
				BOOL big = (v.bounds.size.width >= 6 && v.bounds.size.height >= 6);
				if (top && right && big) {
					HBPostStage(@"panel-hit");
					[(UIControl *)v sendActionsForControlEvents:UIControlEventTouchUpInside];
					return YES;
				}
			}
			for (UIView *sub in [v.subviews reverseObjectEnumerator]) [cand addObject:sub];
		}
	}
	HBPostStage(@"panel-miss");
	return NO;
}

static BOOL HBHasAuthOverlay(void) {
	for (UIWindow *w in HBAllWindows()) {
		if (w.hidden || w.alpha < 0.01) continue;
		NSString *wc = NSStringFromClass([w class]).lowercaseString;
		if ([wc containsString:@"biometric"] || [wc containsString:@"passcode"] || [wc containsString:@"alert"]) return YES;
		NSMutableArray *st = [NSMutableArray arrayWithObject:w];
		int g = 0;
		while (st.count && g++ < 400) {
			UIView *v = st.lastObject; [st removeLastObject];
			NSString *vc = NSStringFromClass([v class]).lowercaseString;
			if ([vc containsString:@"biometric"] || [vc containsString:@"passcode"] ||
			    [vc containsString:@"authsheet"] || [vc containsString:@"secure"]) return YES;
			for (UIView *s in v.subviews) [st addObject:s];
		}
	}
	return NO;
}

static id HBConfigValue(NSString *key) {
	// 设置页写入后必须同步，否则可能读到旧值（禁用开关看起来没用）
	CFPreferencesAppSynchronize(CFSTR("com.dafeiyu.homebackring"));
	CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key,
	                                                 CFSTR("com.dafeiyu.homebackring"));
	if (!v) return nil;
	id obj = (__bridge_transfer id)v;
	return obj;
}

static BOOL HBConfigBool(NSString *key, BOOL def) {
	id v = HBConfigValue(key);
	return v ? [v boolValue] : def;
}

// 广告场景开关：设置页与 App 侧共用同一组键和默认值。
static BOOL HBAdScenarioEnabled(NSString *key) {
	NSDictionary *defaults = @{
		@"splash" : @YES, @"interstitial" : @YES, @"endcard" : @YES,
		@"feed" : @NO, @"reward" : @NO, @"video" : @NO, @"web" : @NO
	};
	id stored = HBConfigValue(@"AdScenarios");
	NSDictionary *scenarios = [stored isKindOfClass:[NSDictionary class]] ? stored : @{};
	id value = scenarios[key] ?: defaults[key];
	return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : NO;
}

// 广告跳过：全局开关 + 每 App 的「关闭广告跳过」覆盖。
static BOOL HBAdsSkipEnabled(void) {
	NSString *bid = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
	id apps = HBConfigValue(@"Apps");
	NSDictionary *profile = [apps isKindOfClass:[NSDictionary class]] ? apps[bid] : nil;
	if ([profile isKindOfClass:[NSDictionary class]] && profile[@"AdSkipOff"]) {
		return ![profile[@"AdSkipOff"] boolValue];
	}
	CFPropertyListRef v = CFPreferencesCopyAppValue(CFSTR("AdsSkip"), CFSTR("com.dafeiyu.homebackring"));
	if (!v) return YES;
	BOOL on = [(__bridge id)v boolValue];
	CFRelease(v);
	return on;
}

// 把 App 侧真实执行结果写进诊断域，自检页/导出报告能看到每一步。
static void HBRecordDiagEvent(NSString *stage, NSString *detail, NSString *page) {
	if (!HBConfigBool(@"Diagnostics", NO)) return;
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
		@"b" : [[NSBundle mainBundle] bundleIdentifier] ?: @"?",
		@"m" : stage ?: @"event",
		@"r" : detail ?: @"-",
		@"pg" : page ?: @"App 侧"
	}];
	while (events.count > 60) [events removeObjectAtIndex:0];
	NSArray *snapshot = events.copy;
	CFPreferencesSetAppValue(CFSTR("Events"), (__bridge CFPropertyListRef)snapshot, domain);
	CFPreferencesAppSynchronize(domain);
}

static void HBRecordAdStage(NSString *stage, NSString *detail) {
	HBRecordDiagEvent(stage, detail, @"广告跳过");
}

// 第三方 App 沙盒写不了诊断域，改用 Darwin 通知把关键节点回传给 SpringBoard 记录。
// 用固定通知名，避免动态创建 CFString 泄漏。
static void HBNotifySBInjected(void) {
	CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
	                                     CFSTR("com.dafeiyu.hb.app-injected"), NULL, NULL, true);
}
static void HBNotifySBGotReq(void) {
	CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
	                                     CFSTR("com.dafeiyu.hb.app-gotreq"), NULL, NULL, true);
}
static void HBNotifySBXHit(void) {
	CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
	                                     CFSTR("com.dafeiyu.hb.app-xhit"), NULL, NULL, true);
}
static void HBNotifySBXLow(void) {
	CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
	                                     CFSTR("com.dafeiyu.hb.app-xlow"), NULL, NULL, true);
}

static BOOL HBClassNameContains(UIView *v, NSArray<NSString *> *tokens) {
	NSString *c = [NSStringFromClass([v class]) lowercaseString];
	for (NSString *t in tokens) if ([c containsString:t]) return YES;
	UIView *p = v.superview;
	for (int i = 0; p && i < 6; i++, p = p.superview) {
		NSString *pc = [NSStringFromClass([p class]) lowercaseString];
		for (NSString *t in tokens) if ([pc containsString:t]) return YES;
	}
	return NO;
}

// 只把「明确是广告容器」或「带倒计时的跳过」当成可点目标，避免误点引导页/正常按钮。
static BOOL HBLooksLikeAdView(UIView *v) {
	static NSArray *tokens = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		tokens = @[ @"splash", @"launchscreen", @"advert", @"adview", @"adbanner", @"广告", @"gdt", @"gdwebview" ];
	});
	if (HBClassNameContains(v, tokens)) return YES;
	if (v.window && v.window.windowLevel > UIWindowLevelNormal + 1) return YES;
	return NO;
}

static BOOL HBAdCountdownText(NSString *label, NSString *text) {
	NSString *s = [NSString stringWithFormat:@"%@ %@", label ?: @"", text ?: @""].lowercaseString;
	if (!([s containsString:@"跳过"] || [s containsString:@"skip"])) return NO;
	NSRange number = [s rangeOfString:@"[0-9]+" options:NSRegularExpressionSearch];
	return number.location != NSNotFound;
}

// 视频播放、网页、登录授权、看图浮层里出现「跳过」时不处理。
static BOOL HBAdUnsafeContext(void) {
	UIViewController *top = HBTopPresented();
	if (!top) return NO;
	static NSArray *unsafe = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		// 网页 / 视频场景由独立开关控制，不再硬排除；登录、授权、看图始终排除。
		unsafe = @[ @"login", @"auth", @"image", @"photo", @"gallery" ];
	});
	NSString *c = [NSStringFromClass([top class]) lowercaseString];
	for (NSString *t in unsafe) if ([c containsString:t]) return YES;
	UIView *v = top.viewIfLoaded;
	if (v && HBClassNameContains(v, unsafe)) return YES;
	return NO;
}

static BOOL HBAdEndcardText(NSString *text) {
	NSString *s = text ?: @"";
	return [s containsString:@"关闭广告"] || [s containsString:@"进入应用"] ||
	       [s.lowercaseString containsString:@"endcard"];
}

// 依据当前页面与候选控件判断属于哪种广告场景。
static NSString *HBAdScenarioForCandidate(UIView *v, NSString *label, NSString *text) {
	UIViewController *top = HBTopPresented();
	NSString *ctx = [NSStringFromClass([top class]) lowercaseString];
	if ([ctx containsString:@"web"] || [ctx containsString:@"browser"]) return @"web";
	if ([ctx containsString:@"player"] || [ctx containsString:@"video"]) return @"video";
	NSString *s = [NSString stringWithFormat:@"%@ %@ %@", NSStringFromClass([v class]), label ?: @"", text ?: @""].lowercaseString;
	if ([s containsString:@"reward"] || [s containsString:@"激励"]) return @"reward";
	if ([s containsString:@"endcard"] || HBAdEndcardText(text)) return @"endcard";
	if ([s containsString:@"splash"] || [s containsString:@"launch"] || [s containsString:@"开屏"]) return @"splash";
	if ([s containsString:@"interstitial"] || [s containsString:@"popup"] || [s containsString:@"插屏"]) return @"interstitial";
	if ([s containsString:@"feed"] || [s containsString:@"信息流"]) return @"feed";
	return @"splash";
}

static BOOL HBAdSkipTap(void) {
	if (HBAdUnsafeContext()) {
		HBRecordAdStage(@"adskip-skip", @"当前页面不适合跳过广告");
		return NO;
	}
	for (UIWindow *w in HBAllWindows()) {
		if (w.hidden || w.alpha < 0.01) continue;
		NSMutableArray *st = [NSMutableArray arrayWithObject:w];
		int g = 0;
		while (st.count && g++ < 6000) {
			UIView *v = st.lastObject; [st removeLastObject];
			if (v.hidden || v.alpha < 0.01 || !v.window) continue;
			NSString *label = (v.accessibilityLabel ?: @"");
			NSString *low = label.lowercaseString;
			NSString *ident = (v.accessibilityIdentifier ?: @"").lowercaseString;
			NSString *text = @"";
			if ([v isKindOfClass:[UILabel class]]) text = ((UILabel *)v).text ?: @"";
			BOOL endcardLike = HBAdEndcardText(text) || HBAdEndcardText(label);
			BOOL skipLike = [label containsString:@"跳过"] || [low containsString:@"skip"] ||
			                [ident containsString:@"skip"] || [text containsString:@"跳过"] || endcardLike;
			if (skipLike && (HBLooksLikeAdView(v) || HBAdCountdownText(label, text) || endcardLike)) {
				NSString *scenario = HBAdScenarioForCandidate(v, label, text);
				if (!HBAdScenarioEnabled(scenario)) {
					HBRecordAdStage(@"adskip-disabled", scenario);
					continue;
				}
				NSString *detail = [NSString stringWithFormat:@"%@|%@|%@", scenario, NSStringFromClass([v class]), text.length ? text : label];
				HBPostStage(@"ad-skip");
				// 1) 自己就是 UIControl
				if ([v isKindOfClass:[UIControl class]]) {
					[(UIControl *)v sendActionsForControlEvents:UIControlEventTouchUpInside];
					HBRecordAdStage(@"adskip-hit", detail);
					return YES;
				}
				// 2) 向上找可点的 UIControl
				UIView *p = v.superview;
				for (int i = 0; p && i < 5; i++, p = p.superview) {
					if ([p isKindOfClass:[UIControl class]]) {
						[(UIControl *)p sendActionsForControlEvents:UIControlEventTouchUpInside];
						HBRecordAdStage(@"adskip-hit", detail);
						return YES;
					}
				}
				// 3) hitTest 命中的视图
				CGPoint pt = [v convertPoint:CGPointMake(CGRectGetMidX(v.bounds), CGRectGetMidY(v.bounds)) toView:w];
				UIView *hit = [w hitTest:pt withEvent:nil];
				for (int i = 0; hit && i < 5; i++, hit = hit.superview) {
					if ([hit isKindOfClass:[UIControl class]]) {
						[(UIControl *)hit sendActionsForControlEvents:UIControlEventTouchUpInside];
						HBRecordAdStage(@"adskip-hit", detail);
						return YES;
					}
				}
				// 4) accessibilityActivate
				if ([v respondsToSelector:NSSelectorFromString(@"accessibilityActivate")] &&
				    [(id)v accessibilityActivate]) {
					HBRecordAdStage(@"adskip-hit", detail);
					return YES;
				}
			}
			for (UIView *sub in [v.subviews reverseObjectEnumerator]) [st addObject:sub];
		}
	}
	return NO;
}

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

// dump 视图层级类名+frame，用于诊断抖音评论面板等自绘浮层结构（限深度/行数避免过大）
static void HBDumpTree(UIView *v, int depth, NSMutableString *out, int *lines) {
	if (!v || depth > 12 || *lines >= 40) return;
	if (v.hidden || v.alpha < 0.01) return;
	CGRect f = v.frame;
	[out appendFormat:@"%*s%@ %.0f,%.0f %.0fx%.0f\n", depth * 2, "",
	    NSStringFromClass([v class]), f.origin.x, f.origin.y, f.size.width, f.size.height];
	(*lines)++;
	for (UIView *sub in v.subviews) HBDumpTree(sub, depth + 1, out, lines);
}

// 抖音诊断：把当前窗口的视图树写进诊断，便于确认评论面板/图片浏览器的真实类名与布局。
static void HBDumpDouyinTree(UIWindow *kw, UIViewController *visTop, UIViewController *pres) {
	if (!HBConfigBool(@"Diagnostics", NO)) return;
	NSString *bid = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
	if (![bid containsString:@"aweme"] && ![bid containsString:@"douyin"]) return;
	NSMutableString *tree = [NSMutableString string];
	[tree appendFormat:@"visTop=%@ pres=%@\n",
	    visTop ? NSStringFromClass([visTop class]) : @"nil",
	    pres ? NSStringFromClass([pres class]) : @"nil"];
	int lines = 1;
	for (UIWindow *w in HBAllWindows()) {
		if (w.hidden || w.alpha < 0.01) continue;
		[tree appendFormat:@"WIN %@ lvl=%.0f\n", NSStringFromClass([w class]), w.windowLevel];
		HBDumpTree(w, 0, tree, &lines);
		if (lines >= 40) break;
	}
	HBRecordDiagEvent(@"douyin-tree", @"抖音视图树", tree);
}

// 抖音平板横屏：评论面板在右半屏、类名未必含 comment，HBCommentPanelClose 找不到。
// 直接在屏幕上找 X 关闭按钮：全屏遍历小控件，X/关闭语义优先，位置仅加分；
// 同时把候选清单经配置域回传 SB，便于报告定位（第三方沙盒写不了诊断域）。
static BOOL HBDouyinFindCloseX(UIWindow *kw) {
	if (!kw) return NO;
	NSString *bid = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
	if (![bid containsString:@"aweme"] && ![bid containsString:@"douyin"]) return NO;
	CGFloat sw = kw.bounds.size.width, sh = kw.bounds.size.height;
	NSMutableArray *stack = [NSMutableArray arrayWithObject:kw];
	NSMutableArray *cands = [NSMutableArray array]; // 候选：@{@"v":view, @"score":n, @"info":str}
	int guard = 0;
	while (stack.count && guard++ < 2500) {
		UIView *v = stack.lastObject; [stack removeLastObject];
		if (v.hidden || v.alpha < 0.01) continue;
		CGRect f = [v convertRect:v.bounds toView:kw];
		if (f.size.width < 8 || f.size.height < 8 || f.size.width > 100 || f.size.height > 100) {
			for (UIView *sub in [v.subviews reverseObjectEnumerator]) [stack addObject:sub];
			continue;
		}
		NSInteger score = 0;
		NSString *label = (v.accessibilityLabel ?: @"");
		NSString *ident = (v.accessibilityIdentifier ?: @"");
		NSString *s = [NSString stringWithFormat:@"%@ %@ %@", label, ident,
		               NSStringFromClass([v class])].lowercaseString;
		if ([s containsString:@"close"] || [s containsString:@"关闭"] ||
		    [s containsString:@"dismiss"] || [s containsString:@"cancel"] ||
		    [s containsString:@"back"] || [s containsString:@"返回"]) score += 12;
		for (UIView *sub in v.subviews) {
			if ([sub isKindOfClass:[UILabel class]]) {
				NSString *t = ((UILabel *)sub).text ?: @"";
				if ([t isEqualToString:@"×"] || [t isEqualToString:@"✕"] ||
				    [t isEqualToString:@"X"] || [t isEqualToString:@"x"] ||
				    [t.lowercaseString containsString:@"close"]) score += 10;
			}
			if ([sub isKindOfClass:[UIImageView class]]) {
				NSString *img = ((UIImageView *)sub).image.accessibilityIdentifier ?: @"";
				if ([img.lowercaseString containsString:@"close"] ||
				    [img.lowercaseString containsString:@"cancel"]) score += 6;
			}
		}
		if (CGRectGetMidX(f) >= sw * 0.55 && f.origin.y <= sh * 0.30) score += 6;
		if (CGRectGetMidX(f) >= sw * 0.45 && f.origin.y <= sh * 0.20) score += 3;
		NSString *info = [NSString stringWithFormat:@"s=%ld %@ at %.0f,%.0f %.0fx%.0f lbl=%@ id=%@",
		                  (long)score, NSStringFromClass([v class]),
		                  f.origin.x, f.origin.y, f.size.width, f.size.height,
		                  label.length > 16 ? [label substringToIndex:16] : label,
		                  ident.length > 16 ? [ident substringToIndex:16] : ident];
		[cands addObject:@{ @"v" : v, @"score" : @(score), @"info" : info }];
		for (UIView *sub in [v.subviews reverseObjectEnumerator]) [stack addObject:sub];
	}
	// 按分数降序
	[cands sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
		return [b[@"score"] compare:a[@"score"]];
	}];
	if (!cands.count) return NO;
	NSDictionary *bestCand = cands[0];
	NSInteger bestScore = [bestCand[@"score"] integerValue];
	UIView *best = bestCand[@"v"];
	NSString *bestInfo = bestCand[@"info"];
	HBRecordDiagEvent(@"douyin-x-candidate", bestInfo, @"X候选");
	if (bestScore < 8) HBNotifySBXLow();
	if (bestScore >= 8) {
		HBAppLog(@"douyin X found %@", bestInfo);
		HBRecordDiagEvent(@"douyin-x", bestInfo, @"找到X");
		HBNotifySBXHit();
		if ([best isKindOfClass:[UIControl class]]) {
			[(UIControl *)best sendActionsForControlEvents:UIControlEventTouchUpInside];
			return YES;
		}
		if ([best respondsToSelector:@selector(accessibilityActivate)] && [(id)best accessibilityActivate]) return YES;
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

#pragma mark - 返回链自愈

// 用「页面类名 + 导航栈深度 + presented」判断页面是否真的变了。
static NSString *HBBackPageKey(UIViewController *vc) {
	if (!vc) return @"nil";
	UINavigationController *nav = vc.navigationController;
	UIViewController *pres = vc.presentedViewController;
	return [NSString stringWithFormat:@"%@|nav:%lu|pres:%@", NSStringFromClass([vc class]),
	        nav ? (unsigned long)nav.viewControllers.count : 0UL,
	        pres ? NSStringFromClass([pres class]) : @"-"];
}

// 导航正在 push/pop、模态正在 present/dismiss 时调用 pop 会被 App 忽略，
// 这类状态要等转场结束再重试，而不是连点把状态彻底卡死。
static BOOL __attribute__((unused)) HBBackTransitionBusy(UIViewController *vc) {
	UIViewController *cur = vc;
	for (int i = 0; cur && i < 12; i++) {
		if (cur.isBeingDismissed || cur.isBeingPresented ||
		    cur.isMovingFromParentViewController || cur.isMovingToParentViewController ||
		    cur.transitionCoordinator) return YES;
		UIViewController *next = cur.presentedViewController ?: cur.parentViewController;
		if (next == cur) break;
		cur = next;
	}
	if (vc.navigationController.transitionCoordinator) return YES;
	return NO;
}

static UINavigationController * __attribute__((unused)) HBBackFindNav(UIViewController *vc) {
	if (vc.navigationController && vc.navigationController.viewControllers.count > 1) return vc.navigationController;
	for (UIWindow *w in HBAllWindows()) {
		UIViewController *root = w.rootViewController;
		NSMutableArray *stack = [NSMutableArray arrayWithObject:root];
		int guard = 0;
		while (stack.count && guard++ < 200) {
			UIViewController *c = stack.lastObject; [stack removeLastObject];
			if (!c) continue;
			if ([c isKindOfClass:[UINavigationController class]] &&
			    c.view.window && ((UINavigationController *)c).viewControllers.count > 1) {
				return (UINavigationController *)c;
			}
			if (c.presentedViewController) [stack addObject:c.presentedViewController];
			for (UIViewController *child in c.childViewControllers) [stack addObject:child];
		}
	}
	return nil;
}

// 绕过自定义导航控制器的 popViewControllerAnimated: 覆盖，直接改导航栈。
static BOOL __attribute__((unused)) HBBackForcePop(UINavigationController *nav, BOOL toRoot) {
	if (!nav) return NO;
	NSArray *vcs = nav.viewControllers;
	if (vcs.count < 2) return NO;
	if (toRoot) {
		[nav setViewControllers:@[ vcs.firstObject ] animated:NO];
		return YES;
	}
	NSMutableArray *stack = [vcs mutableCopy];
	[stack removeLastObject];
	[nav setViewControllers:stack animated:NO];
	return YES;
}

// 有些 App 完全自定义返回按钮：直接给可见控制器发送常见的返回动作。
static BOOL __attribute__((unused)) HBBackSendCustomActions(UIViewController *vc) {
	if (!vc) return NO;
	NSArray *withArg = @[ @"goBack:", @"backButtonClicked:", @"backBtnClick:", @"onBack:", @"handleBack:", @"backAction:" ];
	for (NSString *name in withArg) {
		SEL sel = NSSelectorFromString(name);
		if ([vc respondsToSelector:sel]) {
			((void (*)(id, SEL, id))objc_msgSend)(vc, sel, nil);
			return YES;
		}
	}
	NSArray *noArg = @[ @"back", @"goBack", @"doBack" ];
	for (NSString *name in noArg) {
		SEL sel = NSSelectorFromString(name);
		if ([vc respondsToSelector:sel]) {
			((void (*)(id, SEL))objc_msgSend)(vc, sel);
			return YES;
		}
	}
	return NO;
}

// 内嵌网页用 WKWebView/UIWebView 的 goBack，而不是导航栈。
static BOOL __attribute__((unused)) HBBackWebViewGoBack(void) {
	Class wk = NSClassFromString(@"WKWebView");
	Class ui = NSClassFromString(@"UIWebView");
	for (UIWindow *w in HBAllWindows()) {
		if (w.hidden || w.alpha < 0.01) continue;
		NSMutableArray *stack = [NSMutableArray arrayWithObject:w];
		int guard = 0;
		while (stack.count && guard++ < 3000) {
			UIView *v = stack.lastObject; [stack removeLastObject];
			if (!v || v.hidden || v.alpha < 0.01) continue;
			BOOL web = (wk && [v isKindOfClass:wk]) || (ui && [v isKindOfClass:ui]);
			if (web && [v respondsToSelector:@selector(goBack)]) {
				BOOL can = NO;
				if ([v respondsToSelector:@selector(canGoBack)]) can = ((BOOL (*)(id, SEL))objc_msgSend)(v, @selector(canGoBack));
				if (can) {
					((void (*)(id, SEL))objc_msgSend)(v, @selector(goBack));
					return YES;
				}
			}
			for (UIView *sub in [v.subviews reverseObjectEnumerator]) [stack addObject:sub];
		}
	}
	return NO;
}

// TabBar 里真正可退的是选中页的导航栈，不是 window.rootViewController 本身。
static BOOL __attribute__((unused)) HBBackTabBarPop(UIViewController *vc) {
	UITabBarController *tab = vc.tabBarController;
	if (!tab) return NO;
	UIViewController *selected = tab.selectedViewController;
	UINavigationController *nav = nil;
	if ([selected isKindOfClass:[UINavigationController class]]) nav = (UINavigationController *)selected;
	else nav = selected.navigationController;
	if (!nav || nav.viewControllers.count < 2) return NO;
	NSMutableArray *stack = [nav.viewControllers mutableCopy];
	[stack removeLastObject];
	[nav setViewControllers:stack animated:NO];
	return YES;
}

// 先关模态链再退导航栈：很多 App 的设置页是 present 出来的，直接 pop 外层栈无效。
static BOOL __attribute__((unused)) HBBackDismissRootThenPop(void) {
	UIWindow *kw = HBGetActiveKeyWindow();
	UIViewController *root = kw.rootViewController;
	if (!root) return NO;
	UIViewController *pres = root.presentedViewController;
	if (!pres || pres.isBeingDismissed || HBIsOverlayVC(pres)) return NO;
	[root dismissViewControllerAnimated:NO completion:^{
		UINavigationController *nav = nil;
		if ([root isKindOfClass:[UINavigationController class]]) nav = (UINavigationController *)root;
		else if ([root isKindOfClass:[UITabBarController class]]) {
			UIViewController *sel = ((UITabBarController *)root).selectedViewController;
			if ([sel isKindOfClass:[UINavigationController class]]) nav = (UINavigationController *)sel;
		}
		if (nav && nav.viewControllers.count > 1) {
			NSMutableArray *stack = [nav.viewControllers mutableCopy];
			[stack removeLastObject];
			[nav setViewControllers:stack animated:NO];
		}
	}];
	return YES;
}

// 碰环返回主入口：直接用 3.19 的简单 pop（无转场检查/延迟重试/强制退栈/恢复根页）
static BOOL HBBackWithRecovery(UIViewController *visTop) {
	return HBPopNavChain(visTop);
}

static void HBHandle(void) {
	dispatch_async(dispatch_get_main_queue(), ^{
		NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
		if (now - gLastHandle < 0.6) return;          // 去抖，避免一次退多级（恢复 3.19 原值）
		gLastHandle = now;
		UIApplication *app = [UIApplication sharedApplication];
		if (!app || app.applicationState != UIApplicationStateActive) return;
		BOOL systemApp = [[NSBundle mainBundle].bundleIdentifier hasPrefix:@"com.apple."];
		HBPostStage(@"req");
		// 通知一到就记一条，后面即使被配置闸门拦下也能确认 App 侧确实收到了。
		HBRecordDiagEvent(@"back-req", [[NSBundle mainBundle] bundleIdentifier] ?: @"?", @"App 侧已收到通知");
		HBNotifySBGotReq(); // 回传 SB：本 App 收到了返回请求
		if (!HBConfigBool(@"Enabled", YES)) return;
		NSString *appBid = [[NSBundle mainBundle].bundleIdentifier copy] ?: @"";
		id apps = HBConfigValue(@"Apps");
		NSDictionary *profile = nil;
		if ([apps isKindOfClass:[NSDictionary class]]) {
			id p = ((NSDictionary *)apps)[appBid];
			if ([p isKindOfClass:[NSDictionary class]]) profile = p;
		}
		NSInteger mode = 0;   // 0=跟随全局 1=通用 2=仅原生 3=安全停止 4=禁用
		if (profile) {
			id m = profile[@"Mode"];
			if ([m isKindOfClass:[NSNumber class]]) mode = [m integerValue];
		}
		if (mode == 4) { HBPostStage(@"disabled"); return; }
		if (mode == 3) { HBPostStage(@"safe-stop"); return; }
		id gm = HBConfigValue(@"GlobalMode");
		BOOL profilesOnly = (gm && [gm integerValue] == 1);
		id up = HBConfigValue(@"UnknownPolicy");
		BOOL safeStopUnknown = (up && [up integerValue] == 1);
		if (!profile && profilesOnly) { HBPostStage(@"profiles-only"); return; }
		if (!profile && safeStopUnknown) { HBPostStage(@"safe-stop"); return; }
		BOOL nativeOnly = (mode == 2);
		BOOL preferNative = HBConfigBool(@"PreferNative", NO);
		if ([NSProcessInfo processInfo].systemUptime < gAuthUntil) { HBPostStage(@"alert-skip"); return; }

		UIWindow *kw = HBGetActiveKeyWindow();
		UIViewController *visTop = kw.rootViewController ? HBVisibleChild(kw.rootViewController, 0) : nil;
		UINavigationController *visNav = visTop.navigationController;
		HBRecordDiagEvent(@"back-page", appBid, HBBackPageKey(visTop));

		if (nativeOnly) {
			if (HBBackWithRecovery(visTop)) { HBPostStage(@"pop"); return; }
			HBPostStage(@"native-none");
			return;
		}
		if (preferNative && HBBackWithRecovery(visTop)) { HBPostStage(@"pop-native-first"); return; }

		if (HBKeyboardOnScreen()) {
			[app sendAction:@selector(resignFirstResponder) to:nil from:nil forEvent:nil];
			gKbd = NO;
			HBPostStage(@"kbd");
			return;
		}
		if ([[NSBundle mainBundle].bundleIdentifier containsString:@"coolapk"]) {
			int shown = 0;
			for (UIWindow *w in HBAllWindows()) {
				if (w.hidden || w.alpha < 0.01) continue;
				if (shown++ >= 4) break;
				NSMutableString *tree = [NSMutableString string];
				int lines = 0;
				HBDumpTree(w, 0, tree, &lines);
				HBAppLog(@"TREE win=%@ lvl=%.0f lines=%d\n%@", NSStringFromClass([w class]),
				         w.windowLevel, lines, tree);
			}
		}
		UIViewController *pres = HBTopPresented();
		if ([pres isKindOfClass:[UIAlertController class]]) { HBPostStage(@"alert-skip"); return; }
		if (HBHasAuthOverlay()) { HBPostStage(@"alert-skip"); return; }
		if (HBAdsSkipEnabled() && HBAdSkipTap()) { HBPostStage(@"ad-skip"); return; }
		HBDumpDouyinTree(kw, visTop, pres); // 抖音诊断：记录评论面板/图片浏览器真实结构（仅诊断开启时）
		// 抖音：评论里点开的图片浏览器是覆盖在评论面板上的，先关图片，否则会被评论面板抢先吃掉
		NSString *bidNow = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
		BOOL douyinApp = ([bidNow containsString:@"aweme"]);
		if (douyinApp && HBTriggerAppTapGesture()) { HBAppLog(@"-> douyin image first"); HBPostStage(@"gesture"); return; }
		// 抖音：优先找屏幕上的 X 关闭按钮（平板分屏评论面板类名不含 comment，且 HBCommentPanelClose
		// 可能对 comment 面板点了非关闭控件却返回 YES，导致评论关不掉）——X 优先，再走面板识别。
		if (douyinApp && HBDouyinFindCloseX(kw)) { HBAppLog(@"-> douyin X close"); HBPostStage(@"x-close"); return; }
		BOOL panelClosed = HBCommentPanelClose(kw, visTop, pres);
		if (panelClosed) { HBPostStage(@"panel-hit"); return; }
		HBAppLog(@"req %@ kw=%@ visTop=%@ visNav=%@(%lu) pres=%@",
		         [NSBundle mainBundle].bundleIdentifier,
		         kw ? NSStringFromClass([kw class]) : @"nil",
		         visTop ? NSStringFromClass([visTop class]) : @"nil",
		         visNav ? NSStringFromClass([visNav class]) : @"nil",
		         visNav ? (unsigned long)visNav.viewControllers.count : 0UL,
		         pres ? NSStringFromClass([pres class]) : @"nil");
		// Prefer a visible, explicit close/back control: custom image viewers and sheets
		// often live in the current controller rather than a UIKit presentation stack.
		// 微信/QQ 的图片查看器是“被 present 的导航容器”，直接关容器最可靠
		if (visNav && visNav.presentingViewController && !visNav.isBeingDismissed &&
		    !HBIsOverlayVC(visNav)) {
			HBAppLog(@"-> dismiss modal nav %@", NSStringFromClass([visNav class]));
			HBPostStage(@"dismiss");
			[visNav.presentingViewController dismissViewControllerAnimated:YES completion:nil];
			return;
		}
		// 通用：全屏看图浮层（酷安/朋友圈等）——点一下关闭
		if (systemApp) {
			HBAppLog(@"system app: pop only");
			if (HBPopNavChain(visTop)) { HBAppLog(@"-> pop(nav chain)"); HBPostStage(@"pop"); return; }
			HBAppLog(@"-> none(system)");
			HBPostStage(@"none");
			return;
		}
		if (HBTriggerAppTapGesture()) {
			HBAppLog(@"-> generic image tap");
			HBPostStage(@"gesture");
			return;
		}
		// 普通 presented 控制器（微信朋友圈看图 WCImageFullScreenViewController 这类不在导航容器里的）
		if (pres && pres.presentingViewController && !pres.isBeingDismissed && !HBIsOverlayVC(pres)) {
			HBAppLog(@"-> dismiss presented %@", NSStringFromClass([pres class]));
			[pres.presentingViewController dismissViewControllerAnimated:YES completion:nil];
			return;
		}
		// 兜底优先于点控件：点错控件会消费掉请求
		if (visTop && HBFallbackDirectPresented(visTop)) { HBAppLog(@"-> fallback direct"); HBPostStage(@"dismiss"); return; }
		if (HBTapBackControl()) { HBAppLog(@"-> tapped"); HBPostStage(@"topbar"); return; }
		if (pres && pres.presentingViewController && !pres.isBeingDismissed) {
			HBAppLog(@"-> dismiss %@", NSStringFromClass([pres class]));
			[pres.presentingViewController dismissViewControllerAnimated:YES completion:nil];
			return;
		}
		// 最内层导航栈；不可 pop（count==1）时沿父链继续找（设置：通用页内层栈只有 1 层）
		if (HBBackWithRecovery(visTop)) { HBPostStage(@"pop"); return; }
		if (pres && HBCloseSelectors(pres)) { HBAppLog(@"-> close pres"); return; }
		HBAppLog(@"-> none");
		HBPostStage(@"none");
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

static void HBAuthHook(void) {
	Class cls = objc_getClass("LAContext");
	SEL s1 = NSSelectorFromString(@"evaluatePolicy:localizedReason:reply:");
	Method m1 = class_getInstanceMethod(cls, s1);
	if (m1) {
		IMP o1 = method_getImplementation(m1);
		const char *t1 = method_getTypeEncoding(m1);
		class_replaceMethod(cls, s1, imp_implementationWithBlock(^(id self_, NSInteger policy, id reason, id reply) {
			gAuthUntil = [NSProcessInfo processInfo].systemUptime + 8.0;
			((void (*)(id, SEL, NSInteger, id, id))o1)(self_, s1, policy, reason, reply);
		}), t1);
	}
	SEL s2 = NSSelectorFromString(@"evaluatePolicy:options:reply:");
	Method m2 = class_getInstanceMethod(cls, s2);
	if (m2) {
		IMP o2 = method_getImplementation(m2);
		const char *t2 = method_getTypeEncoding(m2);
		class_replaceMethod(cls, s2, imp_implementationWithBlock(^(id self_, NSInteger policy, id options, id reply) {
			gAuthUntil = [NSProcessInfo processInfo].systemUptime + 8.0;
			((void (*)(id, SEL, NSInteger, id, id))o2)(self_, s2, policy, options, reply);
		}), t2);
	}
}

static void HBCallback(CFNotificationCenterRef c, void *o, CFNotificationName n, const void *obj, CFDictionaryRef u) {
	HBHandle();
}

__attribute__((constructor)) static void HBInit(void) {
	@autoreleasepool {
		if (!NSClassFromString(@"UIApplication")) return;
		NSString *bg = [NSBundle mainBundle].bundleIdentifier ?: @"";
		if (!bg.length) return;
		NSString *bgLow = bg.lowercaseString;
		if ([bgLow containsString:@"springboard"] || [bgLow containsString:@"dragui"] ||
		    [bgLow isEqualToString:@"druid"] || [bgLow containsString:@".druid"]) return;
		[[NSNotificationCenter defaultCenter] addObserverForName:@"UIKeyboardWillShowNotification"
			object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) { gKbd = YES; }];
		[[NSNotificationCenter defaultCenter] addObserverForName:@"UIKeyboardWillHideNotification"
			object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) { gKbd = NO; }];
		HBInstallPresentHook();
		HBAuthHook();
		CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, HBCallback,
		                                CFSTR("com.dafeiyu.homeback.backreq"), NULL,
		                                CFNotificationSuspensionBehaviorDeliverImmediately);
		// 注入命中标记：报告里没有这条就说明该 App 的 dylib 没被加载（filter 未命中或隐根黑名单）。
		HBRecordDiagEvent(@"app-loaded", bg, @"App 侧 dylib 已注入");
		HBNotifySBInjected(); // 回传 SB：本 App 已注入（第三方沙盒写不了诊断域时用）
	}
}
