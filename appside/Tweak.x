// HomeBackRing App 侧 3.0 — 稳定版（无调试日志）
// 顺序：键盘 → 关最上层模态 → 点“返回类”控件 → 导航栈 pop → close 方法
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <LocalAuthentication/LAContext.h>
#include <string.h>
#include <stdarg.h>

// 诊断 NSLog（不打 method swizzling，不影响其他 App 的返回行为）。
// 4.3：放宽到所有 App，改用 [HB-DIAG] 前缀，确保 iPad QQ/抖音的返回路径一定能被抓到；
// 新前缀同时用于区分新旧版本（旧版是 [HB-XHS]/[HB-STAGE]）。
// 只在返回请求到达时输出，量很小；正式发布时如嫌吵可后续再收紧。
static void HBAppLog(NSString *fmt, ...) {
	va_list args; va_start(args, fmt);
	NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
	va_end(args);
	NSLog(@"[HB-DIAG] %@", msg);
}

static void HBPostStage(NSString *stage) {
	NSLog(@"[HB-DIAG-STAGE] %@", stage);
}

static BOOL gKbd = NO;
// 4.3：键盘两步返回的时间窗口。第一次按键收键盘后记录时间戳，
// 短时间内第二次按键强制跳过键盘分支走返回链，避免收键盘通知晚到 / 残留第一响应者
// 导致 HBKeyboardOnScreen 一直为真、第二次按键又只收键盘不返回（iPad QQ 现象）。
static NSTimeInterval gKbdDismissAt = 0;
// SB 侧读到「小黑屋开关关闭」时改用专用通知名，绕开沙盒 App 读不到全局偏好的问题。
static BOOL gNoSpecialReq = NO;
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
	// 4.0.23.51：小红书等自定义输入框用 UICompatibilityInputViewController present，
	// 不一定有 Keyboard 类名窗口，也不能只靠 gKbd（收键盘失败时通知不消失）。
	// 直接找当前第一响应者，是键盘仍在的最可靠信号。
	UIResponder *first = [[UIApplication sharedApplication] valueForKey:@"firstResponder"];
	if (first && ![first isKindOfClass:[UIApplication class]] &&
	    ![first isKindOfClass:[UIWindow class]]) return YES;
	return NO;
}

// 递归找 view 树里的第一响应者并直接 resign。
// 通用的 sendAction:resignFirstResponder to:nil 对自定义输入框（小红书评论区）无效。
static BOOL HBFirstResponderInView(UIView *v, int depth) {
	if (!v || depth > 24) return NO;
	if (v.isFirstResponder) {
		HBAppLog(@"-> kbd first responder %@", NSStringFromClass([v class]));
		[v resignFirstResponder];
		return YES;
	}
	for (UIView *sub in v.subviews) if (HBFirstResponderInView(sub, depth + 1)) return YES;
	return NO;
}

static void HBForceDismissKeyboard(UIWindow *kw) {
	// 1) 逐个 window 递归找第一响应者直接 resign（对自定义输入框最有效）
	BOOL hit = NO;
	for (UIWindow *w in HBAllWindows()) if (HBFirstResponderInView(w, 0)) hit = YES;
	// 2) endEditing 兜底
	for (UIWindow *w in HBAllWindows()) if ([w endEditing:YES]) hit = YES;
	// 3) 保留通用 sendAction（对其他 App 仍有效）
	UIApplication *app = [UIApplication sharedApplication];
	[app sendAction:@selector(resignFirstResponder) to:nil from:nil forEvent:nil];
	HBAppLog(@"-> kbd force dismiss hit=%d", hit ? 1 : 0);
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
	// 4.5.2（机械版跳级修复）：分栏容器优先取 detail（第二列）,
	// 否则通用 child 遍历可能从 master 列找错导航栈，导致 pop 跳级。
	if ([vc isKindOfClass:[UISplitViewController class]]) {
		NSArray *cols = ((UISplitViewController *)vc).viewControllers;
		if (cols.count >= 2) return HBVisibleChild(cols[1], depth + 1);
		if (cols.count == 1) return HBVisibleChild(cols[0], depth + 1);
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
	// 2026-12-05 手机日志证实：cfprefsd 会把 com.dafeiyu.homebackring 解析成
	// 当前 App 自己的容器路径，沙盒 App 里读不到设置页写入的全局 plist，
	// 结果开关全部“看起来没生效”（HBSpecialEnabled 默认返回 YES）。
	// 保留原读取方式，读不到时直接读全局 plist 兜底。
	CFPreferencesAppSynchronize(CFSTR("com.dafeiyu.homebackring"));
	CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key,
	                                                 CFSTR("com.dafeiyu.homebackring"));
	if (v) return (__bridge_transfer id)v;

	static NSArray *fallbackPaths = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		fallbackPaths = @[
			@"/var/mobile/Library/Preferences/com.dafeiyu.homebackring.plist",
			@"/private/var/mobile/Library/Preferences/com.dafeiyu.homebackring.plist",
			@"/var/jb/var/mobile/Library/Preferences/com.dafeiyu.homebackring.plist"
		];
	});
	for (NSString *path in fallbackPaths) {
		NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:path];
		id value = plist[key];
		if (value) return value;
	}
	return nil;
}

static BOOL HBConfigBool(NSString *key, BOOL def) {
	id v = HBConfigValue(key);
	return v ? [v boolValue] : def;
}

// 特殊适配开关（小黑屋）：读 Apps[bid][Special]，默认 YES（保持现有行为）。
// 用户在「App 适配」里关掉后，该 App 的特殊适配全部跳过，退回通用返回链。
static BOOL HBSpecialEnabled(void) {
	NSString *bid = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
	id apps = HBConfigValue(@"Apps");
	NSDictionary *profile = ([apps isKindOfClass:[NSDictionary class]]) ? apps[bid] : nil;
	id raw = ([profile isKindOfClass:[NSDictionary class]]) ? profile[@"Special"] : nil;
	BOOL on = raw ? [raw boolValue] : YES;
	HBAppLog(@"special bid=%@ apps=%@ raw=%@ on=%d", bid,
	         apps ? NSStringFromClass([apps class]) : @"nil",
	         raw ?: @"nil", on ? 1 : 0);
	return on; // 默认开启，未配置的 App 行为不变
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

// 4.3 远程广告规则：App 侧自己读（沙盒内用 HBConfigValue 的兜底路径）。
// 返回合并后的 tokens = 内置 + 远程同名数组，规则更新后动态生效（不缓存）。
static NSArray *HBAdTokens(NSString *key, NSArray *fallback) {
	NSMutableArray *result = [NSMutableArray arrayWithArray:fallback ?: @[]];
	NSDictionary *rules = HBConfigValue(@"AdRules");
	if ([rules isKindOfClass:[NSDictionary class]]) {
		id extra = rules[key];
		if ([extra isKindOfClass:[NSArray class]]) {
			for (id item in (NSArray *)extra) {
				if ([item isKindOfClass:[NSString class]] && [item length] && ![result containsObject:item]) {
					[result addObject:item];
				}
			}
		}
	}
	return result;
}

// 只把「明确是广告容器」或「带倒计时的跳过」当成可点目标，避免误点引导页/正常按钮。
static BOOL HBLooksLikeAdView(UIView *v) {
	NSArray *tokens = HBAdTokens(@"adContainerTokens",
	                             @[ @"splash", @"launchscreen", @"advert", @"adview", @"adbanner", @"广告", @"gdt", @"gdwebview" ]);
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
	// 网页 / 视频场景由独立开关控制，不再硬排除；登录、授权、看图始终排除。
	NSArray *unsafe = HBAdTokens(@"unsafeTokens", @[ @"login", @"auth", @"image", @"photo", @"gallery" ]);
	NSString *c = [NSStringFromClass([top class]) lowercaseString];
	for (NSString *t in unsafe) if ([c containsString:t]) return YES;
	UIView *v = top.viewIfLoaded;
	if (v && HBClassNameContains(v, unsafe)) return YES;
	return NO;
}

static BOOL HBAdEndcardText(NSString *text) {
	NSString *s = text ?: @"";
	NSArray *tokens = HBAdTokens(@"endcardTokens", @[ @"关闭广告", @"进入应用", @"endcard" ]);
	for (NSString *t in tokens) {
		if ([t length] && [s rangeOfString:t options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
	}
	return NO;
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
			// 5.1：过滤负坐标的隐藏控件——iPad QQ 消息列表里有个 QUIHightlightableButton
			// label=返回 f=-46,82，点对它会误弹分享面板（历史问题）。
			BOOL onScreen = (f.origin.x >= -2 && f.origin.y >= -2);
			HBAppLog(@"ctrl %@ label=%@ f=%.0f,%.0f nearTop=%d onScreen=%d",
			         NSStringFromClass([v class]), label, f.origin.x, f.origin.y,
			         nearTop ? 1 : 0, onScreen ? 1 : 0);
			// 只点顶部导航区、在屏幕内的按钮，避免误点聊天工具栏里的“关闭/取消”
			if (onScreen && (nearTop || isBackBtn)) {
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

// 4.4：iPad QQ 聊天页 / 抖音评论面板是「childViewController 浮层」——
// presentingViewController 为 nil，dismiss 分支不命中；而按钮是 Swift 自定义控件
// （QUIHightlightableButton / CommentInteractionBaseButton），sendActionsForControlEvents:
// 不触发，点对了日志却页面没变（QQ 甚至误弹分享面板）。
// 因此对这类浮层：先调用 VC 自身的关闭 selector（走 App 自己的清理逻辑），
// 再尝试直接移除浮层 VC（removeFromParent + view removeFromSuperview），绕开按钮点击。
static BOOL HBCloseOverlayVC(UIViewController *vc, NSString *hint) {
	if (!vc || vc.isBeingDismissed || vc.isMovingFromParentViewController) return NO;
	NSString *c = NSStringFromClass([vc class]);
	// 只处理明确的浮层容器：QQ 聊天浮层 / 抖音评论面板（含横屏分屏的 secondary 容器）
	BOOL overlay = ([c containsString:@"AIOFloatingContainer"] ||   // QQ 聊天浮层
	                [c containsString:@"CommentContainer"] ||        // 抖音评论面板
	                [c containsString:@"CommentPanel"]);
	if (!overlay) return NO;
	HBAppLog(@"overlay vc=%@ hint=%@", c, hint);

	// 1) VC 自身关闭 selector（App 自己的清理逻辑，最安全）
	if (HBCloseSelectors(vc)) { HBAppLog(@"-> overlay close selector"); return YES; }

	// 2) 移除浮层 VC：从父控制器摘除并移除 view（iPad 分栏下浮层是 addChild 上去的）
	UIViewController *parent = vc.parentViewController;
	if (parent || vc.view.superview) {
		HBAppLog(@"-> overlay remove-from-parent");
		[vc willMoveToParentViewController:nil];
		if (vc.view.superview) [vc.view removeFromSuperview];
		[vc removeFromParentViewController];
		return YES;
	}
	return NO;
}

// 4.5：抖音是 iPhone 版（com.ss.iphone.ugc.Aweme）跑在 iPad 上，
// userInterfaceIdiom 仍返回 phone，单靠它判断会让「iPad 浮层关闭」分支完全不进。
// 用设备型号 + 屏幕短边兜底；iPhone 上两个条件都不成立，手机端行为不变。
static BOOL HBIsIPadDevice(void) {
	UIUserInterfaceIdiom idiom = [UIDevice currentDevice].userInterfaceIdiom;
	if (idiom == UIUserInterfaceIdiomPad) return YES;
	NSString *model = [[[UIDevice currentDevice] model] lowercaseString] ?: @"";
	if ([model containsString:@"ipad"]) return YES;
	CGRect sb = [UIScreen mainScreen].bounds;
	if (MIN(CGRectGetWidth(sb), CGRectGetHeight(sb)) >= 700) return YES;
	return NO;
}

static SEL HBGestureAction(UIGestureRecognizer *gr, id *outTarget); // 前向声明（定义在下方）

// 4.7：枚举 UIControl / UIGestureRecognizer 上全部 target/action。
// 抖音之前的第一个手势是 BSTUIGestureRecognizerObserver 埋点，调了等于没点。
static NSArray *HBTargetActionPairs(id obj) __attribute__((unused));
static NSArray *HBTargetActionPairs(id obj) {
	NSMutableArray *out = [NSMutableArray array];
	NSArray *tas = nil;
	@try { tas = [obj valueForKey:@"_targets"]; }
	@catch (__unused NSException *e) { return out; }
	for (id ta in tas) {
		id target = nil;
		SEL action = NULL;
		@try {
			target = [ta valueForKey:@"_target"];
			action = ((SEL (*)(id, SEL))objc_msgSend)(ta, NSSelectorFromString(@"action"));
		} @catch (__unused NSException *e) { continue; }
		if (target && action) [out addObject:@{ @"target": target, @"action": NSStringFromSelector(action) }];
	}
	return out;
}

// 只触发真正的关闭/返回 action，跳过埋点 Observer，避免“点对没反应”。
static BOOL HBFireCloseTargetAction(id target, SEL action, id sender, NSString *tag) __attribute__((unused));
static BOOL HBFireCloseTargetAction(id target, SEL action, id sender, NSString *tag) {
	NSString *an = NSStringFromSelector(action);
	NSString *al = [an lowercaseString];
	NSString *tc = NSStringFromClass([target class]);
	BOOL analytics = ([tc containsString:@"Observer"] || [tc containsString:@"Track"] ||
	                  [tc containsString:@"BST"] || [tc containsString:@"Analytics"] ||
	                  [tc containsString:@"Reporter"] || [al containsString:@"tracker"] ||
	                  [al containsString:@"uitracker"]);
	// 4.8：抖音真实关闭 action 是 CommentInteractionBaseViewTapGestureAction
	// tapActionWithGes:，名字里既没有 close 也没有 dismiss，之前被误过滤。
	BOOL wanted = ([al containsString:@"close"] || [al containsString:@"dismiss"] ||
	               [al containsString:@"hide"] || [al containsString:@"back"] ||
	               [al containsString:@"pop"] || [tc containsString:@"Close"] ||
	               [tc containsString:@"Dismiss"] || [tc containsString:@"TapGestureAction"] ||
	               [al containsString:@"tapaction"]);
	HBAppLog(@"%@ action=%@ %@ skip=%d", tag, tc, an, (analytics || !wanted) ? 1 : 0);
	if (!analytics && wanted) {
		((void (*)(id, SEL, id))objc_msgSend)(target, action, sender);
		return YES;
	}
	return NO;
}

// 5.2：让手势进入 Ended 完成态再触发真实 action。
// 4.8 日志证实抖音关闭按钮的真实 action 是
// CommentInteractionBaseViewTapGestureAction tapActionWithGes:，直接 objc_msgSend 它却关不掉，
// 因为这类手势 action 内部通常检查 recognizer.state == Ended；手动调用时 state 还是 Possible/Changed，
// 于是逻辑被 early-return。这里先把 state 改成 Ended，再调 action，走 App 自己的关闭流程
// （与真实手指点击等价），既能正常收起面板又能让 App 清理复用状态，避免 5.0 强摘 VC 的副作用。
static BOOL HBFireGestureEnded(UIGestureRecognizer *gr, id target, SEL action, NSString *tag) {
	if (!gr || !target || !action) return NO;
	NSInteger before = gr.state;
	@try {
		[gr setValue:@(UIGestureRecognizerStateEnded) forKey:@"state"];
	} @catch (__unused NSException *e) {
		@try { [gr setValue:@(UIGestureRecognizerStateEnded) forKey:@"_state"]; } @catch (__unused NSException *e2) {}
	}
	HBAppLog(@"%@ gr state %ld->%ld", tag, (long)before, (long)gr.state);
	((void (*)(id, SEL, id))objc_msgSend)(target, action, gr);
	@try { [gr setValue:@(before) forKey:@"state"]; } @catch (__unused NSException *e) {}
	return YES;
}

// 抖音评论面板专用关闭：关闭控件是 CommentInteractionBaseButton（label=关闭），
// 竖屏在 y≈340、横屏分屏在 y≈36。旧逻辑只认 y≤140 的顶部按钮，
// 且 Swift 自定义控件 sendActionsForControlEvents 不触发，所以点对也没反应。
// 这里不模拟触摸：直接找它绑定的 tap 手势 target/action 调用，再退到 VC 关闭/移除浮层。
static BOOL HBDouyinCommentClose(UIViewController *visTop, UIViewController *pres, UIWindow *kw) {
	// 5.1：5.0 用 close selector + removeFromParent 强行摘掉评论 VC，
	// 破坏了抖音评论面板的复用状态——再打开评论区就变成静态图片 / 白屏（用户实测）。
	// 手机端评论区返回正常，靠的是点对真实关闭按钮让 App 自己清理状态。
	// 这里回到同一思路：找到评论面板里的关闭控件，sendActions + 手势 target/action，
	// 完全不碰 VC 层级（不 close、不 removeFromParent），交给 App 自己收起。
	UIViewController *panel = nil;
	for (UIViewController *c in @[pres ?: (id)[NSNull null], visTop ?: (id)[NSNull null]]) {
		if (![c isKindOfClass:[UIViewController class]]) continue;
		NSString *cn = NSStringFromClass([c class]);
		if ([cn containsString:@"CommentContainer"] || [cn containsString:@"CommentPanel"]) { panel = c; break; }
	}
	if (!panel && kw) {
		NSMutableArray *st = [NSMutableArray array];
		if (kw.rootViewController) [st addObject:kw.rootViewController];
		int guard = 0;
		while (st.count && guard++ < 160) {
			UIViewController *c = st.lastObject; [st removeLastObject];
			NSString *cn = NSStringFromClass([c class]);
			if ([cn containsString:@"CommentContainer"] || [cn containsString:@"CommentPanel"]) { panel = c; break; }
			if (c.presentedViewController) [st addObject:c.presentedViewController];
			for (UIViewController *child in c.childViewControllers) [st addObject:child];
		}
	}
	if (!panel) return NO;
	UIView *root = panel.isViewLoaded ? panel.view : nil;
	if (!root) return NO;
	HBAppLog(@"dy comment panel=%@", NSStringFromClass([panel class]));

	// 在面板视图树里找关闭控件（label=关闭 / class 含 Close，且 UIControl/Button）
	NSMutableArray *cands = [NSMutableArray array];
	NSMutableArray *stack = [NSMutableArray arrayWithObject:root];
	int guard = 0;
	while (stack.count && guard++ < 3000) {
		UIView *v = stack.lastObject; [stack removeLastObject];
		if (!v || v.hidden || v.alpha < 0.01) continue;
		NSString *label = v.accessibilityLabel ?: @"";
		NSString *low = label.lowercaseString;
		NSString *cls = NSStringFromClass([v class]);
		BOOL closeish = [label containsString:@"关闭"] || [label containsString:@"收起"] ||
		                [low containsString:@"close"] || [low containsString:@"dismiss"] ||
		                [cls containsString:@"Close"];
		BOOL ctrl = [v isKindOfClass:[UIControl class]] || [cls containsString:@"Button"];
		if (closeish && ctrl && ![cands containsObject:v]) [cands addObject:v];
		for (UIView *sub in [v.subviews reverseObjectEnumerator]) [stack addObject:sub];
	}
	for (UIView *v in cands) {
		CGRect f = [v convertRect:v.bounds toView:kw];
		HBAppLog(@"dy comment close cand=%@ label=%@ f=%.0f,%.0f %.0fx%.0f",
		         NSStringFromClass([v class]), v.accessibilityLabel ?: @"",
		         f.origin.x, f.origin.y, f.size.width, f.size.height);
		// 1) UIControl 全部真实 target/action（Swift 自定义控件靠这个）
		if ([v isKindOfClass:[UIControl class]]) {
			for (NSDictionary *pair in HBTargetActionPairs(v)) {
				id target = pair[@"target"];
				SEL sel = NSSelectorFromString(pair[@"action"]);
				if (!target || !sel) continue;
				NSString *an = NSStringFromSelector(sel);
				NSString *tc = NSStringFromClass([target class]);
				BOOL analytics = ([tc containsString:@"Observer"] || [tc containsString:@"BST"] ||
				                  [tc containsString:@"Tracker"] || [tc containsString:@"Track"]);
				BOOL wanted = ([an.lowercaseString containsString:@"close"] ||
				               [an.lowercaseString containsString:@"dismiss"] ||
				               [an.lowercaseString containsString:@"back"] ||
				               [tc containsString:@"TapGestureAction"]);
				HBAppLog(@"dy ctrl action=%@ %@ skip=%d", tc, an, (analytics || !wanted) ? 1 : 0);
				if (!analytics && wanted) {
					// 5.2：UIControl target/action 也走一遍 Ended 手势语义，
					// tapActionWithGes: 这类 action 需要 recognizer 处于完成态。
					((void (*)(id, SEL, id))objc_msgSend)(target, sel, v);
					return YES;
				}
			}
		}
		// 2) tap 手势全部 target/action，跳过埋点。
		// 4.8 日志证实真实关闭 action（tapActionWithGes:）挂在手势上，必须优先于 sendActions；
		// 5.1 就是被提前 return 的 sendActions 挡住才完全没反应。
		UIView *chain = v;
		for (int level = 0; chain && level < 6; level++, chain = chain.superview) {
			for (UIGestureRecognizer *gr in chain.gestureRecognizers) {
				if (![gr isKindOfClass:[UITapGestureRecognizer class]] || !gr.enabled) continue;
				for (NSDictionary *pair in HBTargetActionPairs(gr)) {
					id target = pair[@"target"];
					SEL sel = NSSelectorFromString(pair[@"action"]);
					if (!target || !sel) continue;
					NSString *an = NSStringFromSelector(sel);
					NSString *tc = NSStringFromClass([target class]);
					BOOL analytics = ([tc containsString:@"Observer"] || [tc containsString:@"BST"] ||
					                  [tc containsString:@"Tracker"] || [tc containsString:@"Track"] ||
					                  [an.lowercaseString containsString:@"tracker"]);
					BOOL wanted = ([an.lowercaseString containsString:@"close"] ||
					               [an.lowercaseString containsString:@"dismiss"] ||
					               [an.lowercaseString containsString:@"back"] ||
					               [tc containsString:@"TapGestureAction"] ||
					               [an.lowercaseString containsString:@"tapaction"]);
					HBAppLog(@"dy gr action=%@ %@ skip=%d", tc, an, (analytics || !wanted) ? 1 : 0);
					if (!analytics && wanted) {
						// 5.2：先让手势进入 Ended 完成态再触发，等价于真实手指点击完成，
						// 让 App 自己走关闭流程并清理组件复用状态。
						HBFireGestureEnded(gr, target, sel, @"dy gr");
						return YES;
					}
				}
			}
		}
		// 3) 无障碍激活
		if ([v respondsToSelector:@selector(accessibilityActivate)] && [(id)v accessibilityActivate]) {
			HBAppLog(@"-> dy comment accessibilityActivate");
			return YES;
		}
		// 4) 最后才 sendActions 兜底
		if ([v isKindOfClass:[UIButton class]]) {
			HBAppLog(@"-> dy comment sendActions");
			[(UIButton *)v sendActionsForControlEvents:UIControlEventTouchUpInside];
			return YES;
		}
	}
	HBAppLog(@"dy comment close: no close control found, fall through");
	return NO;
}

static BOOL HBPopNavChain(UIViewController *vc); // 前向声明（定义在下方）

// 4.6：QQ 的返回按钮是 QUIHightlightableButton，之前 sendActions 会误弹分享面板。
// 这里只触发 action 名字含 back/pop/close 的真实 target/action，明确排除 share。
static BOOL HBQQFireBackControl(UIWindow *kw) {
	if (!kw) return NO;
	// 5.0：先收集全部候选再排序。日志里同页有多个「返回」控件：
	// 负坐标的 QUIHightlightableButton(f=-46,82) 是隐藏/离屏的旧控件，点对会误弹分享；
	// 真正可见的是 QUINavIconButton(f=4,23)。必须优先可见、在屏幕内的那个。
	NSMutableArray *cands = [NSMutableArray array];
	NSMutableArray *stack = [NSMutableArray arrayWithObject:kw];
	int guard = 0;
	while (stack.count && guard++ < 3000) {
		UIView *v = stack.lastObject; [stack removeLastObject];
		if (!v || v.hidden || v.alpha < 0.01) continue;
		NSString *label = v.accessibilityLabel ?: @"";
		NSString *low = [label lowercaseString];
		BOOL backish = [label containsString:@"返回"] || [low containsString:@"back"];
		if (backish && ([v isKindOfClass:[UIControl class]] ||
		               [NSStringFromClass([v class]) containsString:@"Button"])) {
			CGRect f = [v convertRect:v.bounds toView:kw];
			CGRect kb = kw.bounds;
			BOOL onScreen = (f.origin.x >= -2 && f.origin.y >= -2 &&
			                 CGRectGetMaxX(f) <= kb.size.width + 2 &&
			                 CGRectGetMaxY(f) <= kb.size.height + 2 && f.size.width > 0);
			HBAppLog(@"qq back cand=%@ label=%@ f=%.0f,%.0f %.0fx%.0f onScreen=%d",
			         NSStringFromClass([v class]), label ?: @"",
			         f.origin.x, f.origin.y, f.size.width, f.size.height, onScreen);
			[cands addObject:@{ @"v": v, @"onScreen": @(onScreen) }];
		}
		for (UIView *sub in [v.subviews reverseObjectEnumerator]) [stack addObject:sub];
	}
	// 可见优先（排在所有离屏控件前面）；同类保持原顺序。
	for (int pass = 0; pass < 2; pass++) {
		for (NSDictionary *entry in cands) {
			BOOL onScreen = [entry[@"onScreen"] boolValue];
			if ((pass == 0) != onScreen) continue;
			UIView *v = entry[@"v"];
			// 5.4：回退到 5.1 已验证竖屏正常的单轮逻辑——HBGestureAction 只取第一个
			// back/pop/close action，不再对 QUINavIcon 做 Ended 态全枚举
			// （5.2/5.3 那套干扰了竖屏原本正常的 onLeftBackNavigationItemClick:）。
			// 1) 手势 target/action
			UIView *chain = v;
			for (int level = 0; chain && level < 5; level++, chain = chain.superview) {
				for (UIGestureRecognizer *gr in chain.gestureRecognizers) {
					if (![gr isKindOfClass:[UITapGestureRecognizer class]] || !gr.enabled) continue;
					id target = nil;
					SEL sel = HBGestureAction(gr, &target);
					if (!target || !sel) continue;
					NSString *an = NSStringFromSelector(sel);
					NSString *al = [an lowercaseString];
					HBAppLog(@"qq back gr=%@ %@", NSStringFromClass([target class]), an);
					if (([al containsString:@"back"] || [al containsString:@"pop"] ||
					     [al containsString:@"close"]) && ![al containsString:@"share"]) {
						((void (*)(id, SEL, id))objc_msgSend)(target, sel, gr);
						return YES;
					}
				}
			}
			// 2) UIControl 的真实 target/action（私有 _targets）
			NSArray *tas = nil;
			@try { tas = [v valueForKey:@"_targets"]; } @catch (__unused NSException *e) { tas = nil; }
			for (id ta in tas) {
				id target = nil;
				SEL action = NULL;
				@try {
					target = [ta valueForKey:@"_target"];
					action = ((SEL (*)(id, SEL))objc_msgSend)(ta, NSSelectorFromString(@"action"));
				} @catch (__unused NSException *e) { target = nil; action = NULL; }
				if (!target || !action) continue;
				NSString *an = NSStringFromSelector(action);
				NSString *al = [an lowercaseString];
				HBAppLog(@"qq back action=%@ %@", NSStringFromClass([target class]), an);
				if (([al containsString:@"back"] || [al containsString:@"pop"] ||
				     [al containsString:@"close"]) && ![al containsString:@"share"]) {
					((void (*)(id, SEL, id))objc_msgSend)(target, action, v);
					return YES;
				}
			}
			// 3) 5.1 兜底：可见按钮取不到 action 时，走手机端同款的 sendActions 点对。
			//    不再合成触摸（对性能/稳定性影响大）。QUINavIconButton 是 QQ 自绘返回按钮，
			//    若 sendActions 仍不生效，就交给后面的 pop/dismiss 链，不再拦。
			if (onScreen && [v isKindOfClass:[UIControl class]]) {
				HBAppLog(@"-> qq back sendActions %@", NSStringFromClass([v class]));
				[(UIControl *)v sendActionsForControlEvents:UIControlEventTouchUpInside];
				return YES;
			}
		}
	}
	return NO;
}

// 5.5 iPad QQ 二级页面（群详情 QQGroupSettingViewController / 群文件 QQKuiklyViewController）：
// 这些页面的返回按钮是 Swift 自绘控件（QUINavIconButtonView/QUINavIconButton），
// 手势 _targets 取不到 back action、sendActions 无效，且 Kuikly 页可能没有"返回" label。
// 这里放宽收集：顶部区域所有可见 UIControl/Button（含无 label 的自绘控件），
// 逐个用 Ended 态手势 action → 无障碍激活 → sendActions 触发；失败再 pop。
static BOOL HBQQSecondaryBack(UIViewController *visTop, UIWindow *kw) {
	if (!kw) return NO;
	NSMutableArray *cands = [NSMutableArray array];
	NSMutableArray *stack = [NSMutableArray arrayWithObject:kw];
	int guard = 0;
	while (stack.count && guard++ < 4000) {
		UIView *v = stack.lastObject; [stack removeLastObject];
		if (!v || v.hidden || v.alpha < 0.01 || v.userInteractionEnabled == NO) continue;
		CGRect f = [v convertRect:v.bounds toView:kw];
		BOOL onScreen = (f.origin.x >= -2 && f.origin.y >= -2 && f.size.width > 0 &&
		                 CGRectGetMaxX(f) <= kw.bounds.size.width + 2 &&
		                 CGRectGetMaxY(f) <= kw.bounds.size.height + 2);
		NSString *vcls = NSStringFromClass([v class]);
		NSString *label = v.accessibilityLabel ?: @"";
		NSString *low = [label lowercaseString];
		BOOL isCtrl = [v isKindOfClass:[UIControl class]] || [vcls containsString:@"Button"];
		// 5.6：5.5 收集「顶部所有可见控件」会先点到 NewDrawerButton（抽屉）、
		// HeadButtonLongPress（账户及设置）、UIButton（群二维码/取消），
		// 横屏直接跳主页、竖屏没反应。这里只收明确带「返回/关闭」语义的控件。
		BOOL backish = ([label containsString:@"返回"] || [low containsString:@"back"] ||
		                [label containsString:@"关闭"] || [low containsString:@"close"] ||
		                [low containsString:@"dismiss"]);
		BOOL otherAction = ([label containsString:@"账户"] || [label containsString:@"设置"] ||
		                    [label containsString:@"群二维码"] || [label containsString:@"分享"] ||
		                    [label containsString:@"搜索"] || [label containsString:@"取消"] ||
		                    [label containsString:@"状态"]);
		if (onScreen && isCtrl && backish && !otherAction && [cands indexOfObject:v] == NSNotFound) {
			[cands addObject:v];
		}
		for (UIView *sub in [v.subviews reverseObjectEnumerator]) [stack addObject:sub];
	}
	// 5.6：精确「返回」优先；同级取更靠左的导航栏返回按钮
	//（右侧的 QUIHightlightableButton label=返回 多为搜索栏返回，不是页面返回）。
	[cands sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
		NSString *la = a.accessibilityLabel ?: @"";
		NSString *lb = b.accessibilityLabel ?: @"";
		BOOL ea = ([la isEqualToString:@"返回"] || [[la lowercaseString] isEqualToString:@"back"]);
		BOOL eb = ([lb isEqualToString:@"返回"] || [[lb lowercaseString] isEqualToString:@"back"]);
		if (ea != eb) return ea ? NSOrderedAscending : NSOrderedDescending;
		CGRect fa = [a convertRect:a.bounds toView:kw];
		CGRect fb = [b convertRect:b.bounds toView:kw];
		if (fa.origin.x < fb.origin.x) return NSOrderedAscending;
		if (fa.origin.x > fb.origin.x) return NSOrderedDescending;
		return NSOrderedSame;
	}];
	// 诊断：把候选返回控件打出来
	for (UIView *v in cands) {
		CGRect f = [v convertRect:v.bounds toView:kw];
		HBAppLog(@"qq sec cand=%@ label=%@ ident=%@ f=%.0f,%.0f %.0fx%.0f",
		         NSStringFromClass([v class]), v.accessibilityLabel ?: @"",
		         v.accessibilityIdentifier ?: @"", f.origin.x, f.origin.y, f.size.width, f.size.height);
	}
	// 安全 pop：只 pop visTop 自己所在的 nav（且 visTop 是栈顶），不走 parent/presenting 链，
	// 避免把底层消息列表/主界面 nav 误 pop 掉。
	UINavigationController *selfNav = visTop.navigationController;
	BOOL canSelfPop = (selfNav && selfNav.viewControllers.count > 1 && selfNav.topViewController == visTop);
	HBAppLog(@"qq sec visTop=%@ nav=%@(%lu) canPop=%d", NSStringFromClass([visTop class]),
	         selfNav ? NSStringFromClass([selfNav class]) : @"nil",
	         selfNav ? (unsigned long)selfNav.viewControllers.count : 0UL, canSelfPop ? 1 : 0);
	for (UIView *v in cands) {
		// 1) 枚举该控件及其父链手势上的全部 target/action，Ended 态触发 back/pop/close
		UIView *chain = v;
		for (int level = 0; chain && level < 5; level++, chain = chain.superview) {
			for (UIGestureRecognizer *gr in chain.gestureRecognizers) {
				if (![gr isKindOfClass:[UITapGestureRecognizer class]] || !gr.enabled) continue;
				for (NSDictionary *pair in HBTargetActionPairs(gr)) {
					id target = pair[@"target"];
					SEL sel = NSSelectorFromString(pair[@"action"]);
					if (!target || !sel) continue;
					NSString *an = NSStringFromSelector(sel);
					NSString *al = [an lowercaseString];
					NSString *tc = NSStringFromClass([target class]);
					BOOL analytics = ([tc containsString:@"Observer"] || [tc containsString:@"BST"] ||
					                  [tc containsString:@"Tracker"] || [al containsString:@"tracker"]);
					BOOL wanted = ([al containsString:@"back"] || [al containsString:@"pop"] ||
					               [al containsString:@"close"] || [al containsString:@"click"] ||
					               [al containsString:@"dismiss"] || [tc containsString:@"TapGestureAction"]);
					HBAppLog(@"qq sec gr=%@ %@ skip=%d", tc, an,
					         (analytics || !wanted || [al containsString:@"share"]) ? 1 : 0);
					if (!analytics && wanted && ![al containsString:@"share"]) {
						HBFireGestureEnded(gr, target, sel, @"qq sec");
						return YES;
					}
				}
			}
		}
		// 2) 无障碍激活（Swift 自绘返回按钮通常走这里）
		if ([v respondsToSelector:@selector(accessibilityActivate)] && [(id)v accessibilityActivate]) {
			HBAppLog(@"-> qq sec accessibilityActivate %@", NSStringFromClass([v class]));
			return YES;
		}
		// 3) 真 UIControl 的 sendActions 兜底（只对系统 UIButton 类生效，QQ 自绘控件无效要跳过）
		NSString *vcls = NSStringFromClass([v class]);
		BOOL systemButton = [v isKindOfClass:[UIButton class]] && ![vcls containsString:@"QUINav"];
		if (systemButton) {
			HBAppLog(@"-> qq sec sendActions %@", vcls);
			[(UIControl *)v sendActionsForControlEvents:UIControlEventTouchUpInside];
			return YES;
		}
	}
	// 4) 安全 pop 自己的 nav（群详情这类是 nav push 的二级页，pop 一层回上一级）
	if (canSelfPop) {
		HBAppLog(@"-> qq sec pop self nav");
		[selfNav popViewControllerAnimated:YES];
		return YES;
	}
	// 5) 最后沿父链 pop（群文件 Kuikly 若是 addChild 浮层，靠主链兜底）
	return NO;
}

// 5.7 iPad QQ 竖屏：按用户要求走手机端同款逐级返回链。
// 5.6 日志确认群详情 QQGroupSettingViewController 有可见 QUINavIconButtonView label=返回，
// 但它是 Swift 自绘控件：sendActions 无效却仍 return YES，把 pop 兜底挡住 → 按了没反应；
// 而群文件 QQKuiklyViewController 没有可见返回按钮，落到 pop nav count=3 逐级返回成功。
// 手机端主链本来就是原生 pop 优先（preferNative），这里同样把单层 pop 提前：
// 群详情 nav(2) / 群文件 nav(3) 都能安全 pop 一层，点对只作为 pop 失败后的兜底。
// 横屏沿用 5.6 的 HBQQSecondaryBack，完全不动。
static BOOL HBQQPhoneStyleBack(UIViewController *visTop, UIWindow *kw) {
	// 只 pop visTop 自己所在的 nav 一层（群详情 nav(2) / 群文件 nav(3) 都是栈顶），
	// 严格逐级；不沿 parent/presenting 链，避免误退 present 出来的页面。
	UINavigationController *ownNav = visTop.navigationController;
	if (ownNav && ownNav.topViewController == visTop && ownNav.viewControllers.count > 1) {
		HBAppLog(@"-> qq phone-style pop own nav count=%lu",
		         (unsigned long)ownNav.viewControllers.count);
		[ownNav popViewControllerAnimated:YES];
		return YES;
	}
	if (HBQQFireBackControl(kw)) { HBAppLog(@"-> qq phone-style back control"); return YES; }
	if (HBTapBackControl()) { HBAppLog(@"-> qq phone-style topbar tap"); return YES; }
	if (visTop && HBPopNavChain(visTop)) { HBAppLog(@"-> qq phone-style pop chain"); return YES; }
	return NO;
}

// 4.5 iPad QQ 聊天页：日志确认 visTop=AIOLib.AIORichBoardContainerViewController、
// visNav=QQNavigationController(1)（栈深 1，pop 无效），按返回走 none。
// 第一下返回已经摘掉 AIOFloatingContainerViewController，这一下要关掉真正的聊天 VC 回消息列表。
static BOOL HBQQChatClose(UIViewController *visTop, UIWindow *kw) {
	if (!kw) return NO;
	NSString *top = NSStringFromClass([visTop class]);
	BOOL topIsChat = ([top containsString:@"AIORichBoard"] || [top containsString:@"AIOChat"] ||
	                  [top containsString:@"ChatViewController"]);
	// 5.5：群详情(QQGroupSettingViewController)/群文件(QQKuiklyViewController)等二级页
	// 不是聊天页，不能用全局搜到的底层 GroupAIOChatViewController 顶替处理——
	// 那会点对当前页的"返回"控件，失败后仍 return YES，挡住主链正确的 pop/dismiss 兜底。
	// visTop=nil 是聊天页浮层摘除后的二次调用（1896 行），保持原逻辑。
	if (visTop && !topIsChat) {
		HBAppLog(@"qq chat close skip: visTop=%@ not a chat page", top);
		return NO;
	}

	UIViewController *chatVC = nil;
	UIViewController *c = topIsChat ? visTop : nil;
	for (int i = 0; c && i < 12; i++) {
		NSString *cn = NSStringFromClass([c class]);
		if ([cn containsString:@"ChatViewController"] || [cn containsString:@"AIOFloatingContainer"]) {
			chatVC = c; break;
		}
		c = c.parentViewController ?: c.presentingViewController;
	}
	if (!chatVC) {
		NSMutableArray *st = [NSMutableArray array];
		if (kw.rootViewController) [st addObject:kw.rootViewController];
		int guard = 0;
		while (st.count && guard++ < 160) {
			UIViewController *x = st.lastObject; [st removeLastObject];
			NSString *cn = NSStringFromClass([x class]);
			// 4.8：第一下已经把 AIOFloatingContainer 的 view 摘掉，window 为 nil，
			// 不能再要求 viewIfLoaded.window，否则一次返回时找不到聊天 VC。
			if ([cn containsString:@"ChatViewController"] || [cn containsString:@"AIOFloatingContainer"]) {
				chatVC = x; break;
			}
			if (x.presentedViewController) [st addObject:x.presentedViewController];
			for (UIViewController *child in x.childViewControllers) [st addObject:child];
		}
	}
	if (!chatVC) { HBAppLog(@"qq chat vc NOT FOUND from %@", top); return NO; }
	HBAppLog(@"qq chat vc=%@ from %@", NSStringFromClass([chatVC class]), top);

	// 0) 4.6：先触发真正的返回按钮 action（过滤掉会误弹分享面板的 share action）
	if (HBQQFireBackControl(kw)) { HBAppLog(@"-> qq chat back control"); return YES; }
	// 1) App 自己的关闭方法（最安全，会保留消息列表/分栏状态）
	if (HBCloseSelectors(chatVC)) { HBAppLog(@"-> qq chat close selector"); return YES; }
	// 2) 找聊天页上的返回/关闭控件，Swift 自定义控件优先走 tap 手势 target/action
	UIView *root = chatVC.isViewLoaded ? chatVC.view : nil;
	if (root) {
		NSMutableArray *stack = [NSMutableArray arrayWithObject:root];
		int guard = 0;
		while (stack.count && guard++ < 2500) {
			UIView *v = stack.lastObject; [stack removeLastObject];
			if (!v || v.hidden || v.alpha < 0.01) continue;
			NSString *label = v.accessibilityLabel ?: @"";
			NSString *low = label.lowercaseString;
			BOOL closeish = [label containsString:@"返回"] || [label containsString:@"关闭"] ||
			                [low containsString:@"back"] || [low containsString:@"close"];
			if (closeish && ([v isKindOfClass:[UIControl class]] ||
			                 [NSStringFromClass([v class]) containsString:@"Button"])) {
				UIView *chain = v;
				for (int level = 0; chain && level < 5; level++, chain = chain.superview) {
					for (UIGestureRecognizer *gr in chain.gestureRecognizers) {
						if (![gr isKindOfClass:[UITapGestureRecognizer class]] || !gr.enabled) continue;
						id target = nil;
						SEL sel = HBGestureAction(gr, &target);
						if (target && sel) {
							HBAppLog(@"-> qq chat tap %@ %s", NSStringFromClass([target class]), sel_getName(sel));
							((void (*)(id, SEL, id))objc_msgSend)(target, sel, gr);
							return YES;
						}
					}
				}
				if ([v isKindOfClass:[UIControl class]]) {
					[(UIControl *)v sendActionsForControlEvents:UIControlEventTouchUpInside];
					return YES;
				}
			}
			for (UIView *sub in [v.subviews reverseObjectEnumerator]) [stack addObject:sub];
		}
	}
	// 3) 内层导航栈若能 pop 就 pop
	if (HBPopNavChain(chatVC)) { HBAppLog(@"-> qq chat pop"); return YES; }
	// 4) 最后摘除聊天 VC（保留主界面，只移除聊天层）
	if (chatVC.parentViewController || chatVC.view.superview) {
		HBAppLog(@"-> qq chat remove-from-parent");
		[chatVC willMoveToParentViewController:nil];
		if (chatVC.view.superview) [chatVC.view removeFromSuperview];
		[chatVC removeFromParentViewController];
		return YES;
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
	NSString *bidLow = [bid lowercaseString];
	if (![bidLow containsString:@"aweme"] && ![bidLow containsString:@"douyin"]) return;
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
static SEL HBGestureAction(UIGestureRecognizer *gr, id *outTarget); // 前向声明（定义在下方）

// 通用：在屏幕上找 X 关闭按钮（抖音评论右上角、小红书看图左上角等）。
// 全屏遍历小控件，X/关闭语义优先，四角位置加分；识别不到不误伤，并支持 tap 手势触发。
static BOOL HBDouyinFindCloseX(UIWindow *kw) {
	if (!kw) return NO;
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
		// 边缘加分：不限制 X 必须在顶部，四角/边缘都算（用户要求「不管叉在什么地方」）
		BOOL nearTop = f.origin.y <= sh * 0.22;
		BOOL nearBottom = CGRectGetMaxY(f) >= sh * 0.78;
		BOOL nearLeft = CGRectGetMidX(f) <= sw * 0.15;
		BOOL nearRight = CGRectGetMidX(f) >= sw * 0.85;
		if (nearTop || nearBottom) score += 4;
		if (nearLeft || nearRight) score += 4;
		if ((nearTop || nearBottom) && (nearLeft || nearRight)) score += 4; // 四角再加权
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
		HBAppLog(@"X found %@", bestInfo);
		HBRecordDiagEvent(@"douyin-x", bestInfo, @"找到X");
		HBNotifySBXHit();
		if ([best isKindOfClass:[UIControl class]]) {
			[(UIControl *)best sendActionsForControlEvents:UIControlEventTouchUpInside];
			return YES;
		}
		// 小红书这类浮层的 X 是 UIView + UITapGestureRecognizer，不是 UIControl。
		// 沿候选 view 及其父链找 tap 手势，直接调 target/action（HBGestureAction 用 KVC 取私有 targets）。
		UIView *chain = best;
		for (int level = 0; chain && level < 4; level++, chain = chain.superview) {
			for (UIGestureRecognizer *gr in chain.gestureRecognizers) {
				if (![gr isKindOfClass:[UITapGestureRecognizer class]] || !gr.enabled) continue;
				id target = nil;
				SEL sel = HBGestureAction(gr, &target);
				if (target && sel) {
					HBAppLog(@"X tap gr on %@ -> %@ %s", NSStringFromClass([chain class]),
					         NSStringFromClass([target class]), sel_getName(sel));
					HBRecordDiagEvent(@"x-gesture", [NSString stringWithFormat:@"%@ %s", NSStringFromClass([target class]), sel_getName(sel)], @"X手势触发");
					((void (*)(id, SEL, id))objc_msgSend)(target, sel, gr);
					return YES;
				}
			}
		}
		if ([best respondsToSelector:@selector(accessibilityActivate)] && [(id)best accessibilityActivate]) return YES;
	}
	return NO;
}

static BOOL HBPopNavChain(UIViewController *vc) {
	UIViewController *cur = vc;
	for (int guard = 0; cur && guard < 20; guard++) {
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

// 4.5.2（机械版跳级修复）：兜底全局 DFS 找可 pop 的导航栈。
// 深层容器里 visTop 的 parent 链找不到导航栈时，不再退化成 dismiss 整页（跳级）。
static BOOL HBPopNavDFS(UIViewController *root) {
	if (!root) return NO;
	NSMutableArray *stack = [NSMutableArray arrayWithObject:root];
	int guard = 0;
	while (stack.count && guard++ < 200) {
		UIViewController *vc = stack.lastObject;
		[stack removeLastObject];
		if (!vc || vc.isBeingDismissed || HBIsOverlayVC(vc)) continue;
		if ([vc isKindOfClass:[UINavigationController class]] &&
		    ((UINavigationController *)vc).viewControllers.count > 1) {
			HBAppLog(@"-> dfs pop nav %@ count=%lu", NSStringFromClass([vc class]),
			         (unsigned long)((UINavigationController *)vc).viewControllers.count);
			[((UINavigationController *)vc) popViewControllerAnimated:YES];
			return YES;
		}
		for (UIViewController *child in vc.childViewControllers) [stack addObject:child];
		if (vc.presentedViewController) [stack addObject:vc.presentedViewController];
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
		// 小红书看图浮层：跟酷安一样是全屏 tap 视图，但类名/action 名不含关键词，
		// 导致 HBIsImageBrowserLike 识别不到。对小红书放宽为「全屏 tap 即触发」。
		NSString *bid = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
		// 只放宽「图片浏览器」类；视频浮层的 VFGestureView 是埋点手势，放宽会误命中 trackEvent:。
	NSString *tapClass = NSStringFromClass([best class]);
	BOOL relaxedXHS = HBSpecialEnabled() && [bid containsString:@"xingin"] &&
	    ([tapClass containsString:@"Gallery"] || [tapClass containsString:@"Photo"] ||
	     [tapClass containsString:@"Image"] || [tapClass containsString:@"Picture"]);
		for (UIGestureRecognizer *gr in best.gestureRecognizers) {
			if (![gr isKindOfClass:[UITapGestureRecognizer class]]) continue;
			id target = nil;
			SEL sel = HBGestureAction(gr, &target);
			BOOL ok = HBIsImageBrowserLike(best, sel) || (target && HBIsImageBrowserLike(best, NULL));
			if (relaxedXHS && target && sel) ok = YES;
			HBAppLog(@"tap gr on %@ target=%@ sel=%s ok=%d", NSStringFromClass([best class]),
			         target ? NSStringFromClass([target class]) : @"nil",
			         sel ? sel_getName(sel) : "NULL", ok ? 1 : 0);
			// 诊断：把类名/action 记下来，下一版可精准收紧（酷安当年就是靠 dump 类名解决的）
			HBRecordDiagEvent(@"tap-candidate",
			                  [NSString stringWithFormat:@"%@ sel=%s target=%@",
			                   NSStringFromClass([best class]), sel ? sel_getName(sel) : "NULL",
			                   target ? NSStringFromClass([target class]) : @"nil"],
			                  @"全屏tap候选");
			if (ok && target && sel) {
				((void (*)(id, SEL, id))objc_msgSend)(target, sel, gr);
				return YES;
			}
		}
	}
	return NO;
}

static UIViewController *HBFindMediaViewerVC(UIViewController *root, UIWindow *kw); // 前向声明（定义在下方）

// 5.4 抖音评论区图片关闭：借用小红书 HBXHSGalleryClose 的思路——
// 图片浏览器是覆盖在评论面板上的浮层，左上角有关闭按钮（返回箭头/X）。
// 抖音的全屏 tap 命中的是 BSTUIGestureRecognizerObserver 埋点，
// HBIsImageBrowserLike 识别不到类名 → HBTriggerAppTapGesture 关不掉它。
// 这里不依赖 tap，而是：① 全 window 找左上角关闭按钮点对；② 找图片浮层 VC 直接 dismiss。
static BOOL HBDouyinImageClose(UIViewController *visTop, UIViewController *pres, UIWindow *kw) {
	if (!kw) return NO;
	// 判断当前是否处于「图片浏览」而非普通评论面板：
	// 图片浮层存在时，会出现接近全屏的大图 UIImageView（覆盖评论面板）。
	// 用「左上角有关闭按钮 + 有大图」双重条件，避免误伤视频页/评论面板本身。
	NSMutableArray *stack = [NSMutableArray arrayWithObject:kw];
	int guard = 0;
	UIControl *closeBtn = nil;
	CGFloat bestArea = 0;
	BOOL hasBigImage = NO;
	while (stack.count && guard++ < 3000) {
		UIView *v = stack.lastObject; [stack removeLastObject];
		if (!v || v.hidden || v.alpha < 0.01) continue;
		CGRect f = [v convertRect:v.bounds toView:kw];
		// 大图特征：接近全屏的 UIImageView（图片浏览器的主图）
		if ([v isKindOfClass:[UIImageView class]] &&
		    f.size.width >= kw.bounds.size.width * 0.6 &&
		    f.size.height >= kw.bounds.size.height * 0.6) hasBigImage = YES;
		// 左上角关闭按钮（小红书同款：左上区域、20~64 的控件，可含 UIImageView 或 label=返回/关闭）
		if ([v isKindOfClass:[UIControl class]] && v.userInteractionEnabled) {
			BOOL topLeft = f.origin.x >= 0 && f.origin.x <= kw.bounds.size.width * 0.16 &&
			               f.origin.y >= 0 && f.origin.y <= kw.bounds.size.height * 0.20 &&
			               f.size.width >= 20 && f.size.width <= 64 &&
			               f.size.height >= 20 && f.size.height <= 64;
			if (topLeft) {
				NSString *label = v.accessibilityLabel ?: @"";
				NSString *low = label.lowercaseString;
				NSString *cn = NSStringFromClass([v class]);
				BOOL hasImg = NO;
				for (UIView *sub in v.subviews) if ([sub isKindOfClass:[UIImageView class]]) { hasImg = YES; break; }
				BOOL ok = hasImg || [label containsString:@"返回"] || [label containsString:@"关闭"] ||
				          [low containsString:@"back"] || [low containsString:@"close"] ||
				          [cn containsString:@"Close"] || [cn containsString:@"Back"];
				if (ok) {
					CGFloat area = f.size.width * f.size.height;
					if (area > bestArea) { bestArea = area; closeBtn = (UIControl *)v; }
				}
			}
		}
		for (UIView *sub in [v.subviews reverseObjectEnumerator]) [stack addObject:sub];
	}
	HBAppLog(@"dy image close: visTop=%@ pres=%@ bigImg=%d closeBtn=%@",
	         NSStringFromClass([visTop class]), NSStringFromClass([pres class]),
	         hasBigImage ? 1 : 0, closeBtn ? NSStringFromClass([closeBtn class]) : @"nil");
	// 没找到关闭按钮、也没有大图特征 → 不是图片浏览器，交给后续链
	if (!closeBtn && !hasBigImage) return NO;
	// ① 点对左上角关闭按钮：真 UIKit 按钮走 sendActions；自绘控件走手势/UIControl action
	if (closeBtn) {
		if ([closeBtn isKindOfClass:[UIButton class]]) {
			HBAppLog(@"-> dy image sendActions %@", NSStringFromClass([closeBtn class]));
			[(UIButton *)closeBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
			HBPostStage(@"dy-image-close");
			return YES;
		}
		for (NSDictionary *pair in HBTargetActionPairs(closeBtn)) {
			id target = pair[@"target"];
			SEL sel = NSSelectorFromString(pair[@"action"]);
			if (!target || !sel) continue;
			NSString *tc = NSStringFromClass([target class]);
			NSString *al = [NSStringFromSelector(sel) lowercaseString];
			if ([tc containsString:@"Observer"] || [tc containsString:@"BST"] || [al containsString:@"track"]) continue;
			HBAppLog(@"-> dy image ctrl action %@ %@", tc, NSStringFromSelector(sel));
			((void (*)(id, SEL, id))objc_msgSend)(target, sel, closeBtn);
			HBPostStage(@"dy-image-close");
			return YES;
		}
		for (UIGestureRecognizer *gr in closeBtn.gestureRecognizers) {
			if (![gr isKindOfClass:[UITapGestureRecognizer class]] || !gr.enabled) continue;
			for (NSDictionary *pair in HBTargetActionPairs(gr)) {
				id target = pair[@"target"];
				SEL sel = NSSelectorFromString(pair[@"action"]);
				if (!target || !sel) continue;
				NSString *tc = NSStringFromClass([target class]);
				NSString *al = [NSStringFromSelector(sel) lowercaseString];
				if ([tc containsString:@"Observer"] || [tc containsString:@"BST"] || [al containsString:@"track"]) continue;
				HBAppLog(@"-> dy image gr action %@ %@", tc, NSStringFromSelector(sel));
				HBFireGestureEnded(gr, target, sel, @"dy image");
				HBPostStage(@"dy-image-close");
				return YES;
			}
		}
	}
	// ② 找图片浮层 VC 直接 dismiss（小红书 media viewer 同款兜底）
	UIViewController *viewer = HBFindMediaViewerVC(visTop, kw) ?: HBFindMediaViewerVC(pres, kw);
	if (viewer && viewer.presentingViewController) {
		HBAppLog(@"-> dy image dismiss viewer %@", NSStringFromClass([viewer class]));
		[viewer.presentingViewController dismissViewControllerAnimated:YES completion:nil];
		HBPostStage(@"dy-image-dismiss");
		return YES;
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

// fail-close：小红书看图浮层是黑底全屏 + 无列表，识别不到时禁止兜底 pop，
// 避免 pop 掉详情页导致「跳两级」。宁可让用户再按一次，也不误退页面。
static BOOL HBLooksLikeMediaOverlay(UIViewController *visTop, UIWindow *kw) {
	if (!visTop || !kw) return NO;
	UIView *v = visTop.isViewLoaded ? visTop.view : nil;
	if (!v) return NO;
	CGRect f = [v convertRect:v.bounds toView:kw];
	if (CGRectIsNull(f)) f = v.bounds;
	// 必须是接近全屏
	if (f.size.width < kw.bounds.size.width * 0.9 || f.size.height < kw.bounds.size.height * 0.9) return NO;
	// 有列表/表格 → 是正常内容页，不是看图浮层，允许 pop
	__block BOOL hasList = NO;
	NSMutableArray *stack = [NSMutableArray arrayWithObject:v];
	int guard = 0;
	while (stack.count && guard++ < 400) {
		UIView *x = stack.lastObject; [stack removeLastObject];
		if ([x isKindOfClass:[UITableView class]] || [x isKindOfClass:[UICollectionView class]]) {
			hasList = YES; break;
		}
		for (UIView *sub in x.subviews) [stack addObject:sub];
	}
	if (hasList) return NO;
	// 深色背景（看图浮层典型黑底）—— UIColor 背景 或 CALayer 背景都算
	UIColor *bg = v.backgroundColor;
	CGFloat r = 0, g = 0, b = 0, a = 0;
	if (bg && [bg respondsToSelector:@selector(getRed:green:blue:alpha:)]) {
		[bg getRed:&r green:&g blue:&b alpha:&a];
		if (a > 0.5 && r < 0.2 && g < 0.2 && b < 0.2) return YES;
	}
	// CALayer.backgroundColor（小红书浮层可能设在这里）
	CGColorRef cg = v.layer.backgroundColor;
	if (cg) {
		const CGFloat *comp = CGColorGetComponents(cg);
		size_t n = CGColorGetNumberOfComponents(cg);
		if (n >= 3 && comp[0] < 0.2 && comp[1] < 0.2 && comp[2] < 0.2 &&
		    CGColorGetAlpha(cg) > 0.5) return YES;
	}
	return NO;
}

// 找 visTop 子树里最接近"看图浮层"的 presented VC：全屏、深色、无列表。
// 小红书看图浮层可能是 child VC 或独立 present，不总是顶层 presented。
static UIViewController *HBFindMediaViewerVC(UIViewController *root, UIWindow *kw) {
	if (!root || !kw) return nil;
	NSMutableArray *stack = [NSMutableArray arrayWithObject:root];
	int guard = 0;
	while (stack.count && guard++ < 80) {
		UIViewController *vc = stack.lastObject; [stack removeLastObject];
		if (HBIsOverlayVC(vc) || vc.isBeingDismissed) continue;
		if ([vc isKindOfClass:[UINavigationController class]]) {
			for (UIViewController *c in ((UINavigationController *)vc).viewControllers) [stack addObject:c];
			continue;
		}
		if ([vc isKindOfClass:[UITabBarController class]]) {
			if (((UITabBarController *)vc).selectedViewController) [stack addObject:((UITabBarController *)vc).selectedViewController];
			continue;
		}
		// 候选：presented 出来的 VC，且看起来像媒体浮层
		if (vc.presentingViewController && HBLooksLikeMediaOverlay(vc, kw)) {
			HBAppLog(@"media viewer VC found %@", NSStringFromClass([vc class]));
			return vc;
		}
		for (UIViewController *child in vc.childViewControllers) [stack addObject:child];
		if (vc.presentedViewController) [stack addObject:vc.presentedViewController];
	}
	return nil;
}

// 小红书看图适配器：关闭按钮是左上角 44x44 UIButton（内含 26x26 UIImageView），
// 位于 GalleryGradientView 下，不在 GalleryHeaderView 子树里。全 window 找左上角最大按钮。
static BOOL HBXHSGalleryClose(UIViewController *visTop, UIWindow *kw) {
	NSString *vcName = NSStringFromClass([visTop class]);
	if (![vcName containsString:@"GalleryViewInterface"]) return NO;
	if (!kw) return NO;
	NSMutableArray *stack = [NSMutableArray arrayWithObject:kw];
	int guard = 0;
	UIButton *closeBtn = nil;
	CGFloat bestArea = 0;
	int btnCount = 0;
	while (stack.count && guard++ < 3000) {
		UIView *v = stack.lastObject; [stack removeLastObject];
		if ([v isKindOfClass:[UIButton class]] && !v.hidden && v.alpha > 0.5) {
			CGRect f = [v convertRect:v.bounds toView:kw];
			BOOL hasImg = NO;
			for (UIView *sub in v.subviews) if ([sub isKindOfClass:[UIImageView class]]) { hasImg = YES; break; }
			// 只记左上角区域的按钮（诊断用）
			BOOL inTopLeft = f.origin.x <= kw.bounds.size.width * 0.12 &&
			                 f.origin.y <= kw.bounds.size.height * 0.18;
			if (inTopLeft) {
				btnCount++;
				HBAppLog(@"  xhs btn: %@ f=%.0f,%.0f %.0fx%.0f img=%d", NSStringFromClass([v class]),
				         f.origin.x, f.origin.y, f.size.width, f.size.height, hasImg ? 1 : 0);
			}
			// 关闭 X：左上角、约 44x44、内含图片视图。取面积最大的符合项。
			CGFloat area = f.size.width * f.size.height;
			if (inTopLeft && hasImg && f.size.width >= 38 && f.size.width <= 60 &&
			    f.size.height >= 38 && f.size.height <= 60 && area > bestArea) {
				closeBtn = (UIButton *)v; bestArea = area;
			}
		}
		for (UIView *sub in v.subviews) [stack addObject:sub];
	}
	if (!closeBtn) {
		HBAppLog(@"-> xhs gallery close: NOT FOUND topLeftBtns=%d", btnCount);
		return NO;
	}
	HBAppLog(@"-> xhs gallery close button found: %@", NSStringFromClass([closeBtn class]));
	HBPostStage(@"xhs-gallery-close");
	[closeBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
	return YES;
}

// 小红书视频浮层适配器（4.0.23.49）：
// 4.0.23.48 日志确认视频页 visTop/pres = XYVFFloatingViewController，
// 左上角关闭按钮 XYInstantButton f=16,35 28x28；通用 tap 会命中
// XYOldNoteModule.VFGestureView -> XYAutoTrackGestureTarget trackEvent:（埋点，点了没反应）。
static BOOL HBXHSVideoClose(UIViewController *visTop, UIWindow *kw) {
	NSString *vcName = NSStringFromClass([visTop class]);
	if (![vcName containsString:@"VFFloating"]) return NO;
	if (!kw) return NO;
	NSMutableArray *stack = [NSMutableArray arrayWithObject:kw];
	int guard = 0;
	UIControl *closeBtn = nil;
	CGFloat bestArea = 0;
	while (stack.count && guard++ < 3000) {
		UIView *v = stack.lastObject; [stack removeLastObject];
		if ([v isKindOfClass:[UIControl class]] && !v.hidden && v.alpha > 0.5 && v.userInteractionEnabled) {
			CGRect f = [v convertRect:v.bounds toView:kw];
			BOOL topLeft = f.origin.x >= 0 && f.origin.x <= 60 && f.origin.y >= 0 && f.origin.y <= 80;
			BOOL sizeOK = f.size.width >= 20 && f.size.width <= 48 && f.size.height >= 20 && f.size.height <= 48;
			NSString *cn = NSStringFromClass([v class]);
			BOOL nameOK = [cn containsString:@"InstantButton"] || [cn containsString:@"Close"] ||
			              [cn containsString:@"Back"] || [v isKindOfClass:[UIButton class]];
			if (topLeft && sizeOK && nameOK) {
				CGFloat area = f.size.width * f.size.height;
				if (area > bestArea) { bestArea = area; closeBtn = (UIControl *)v; }
			}
		}
		for (UIView *sub in v.subviews) [stack addObject:sub];
	}
	if (!closeBtn) { HBAppLog(@"-> xhs video close: NOT FOUND"); HBPostStage(@"xhs-video-miss"); return NO; }
	CGRect cf = [closeBtn convertRect:closeBtn.bounds toView:kw];
	HBAppLog(@"-> xhs video close btn %@ f=%.0f,%.0f %.0fx%.0f", NSStringFromClass([closeBtn class]),
	         cf.origin.x, cf.origin.y, cf.size.width, cf.size.height);
	HBPostStage(@"xhs-video-close");
	if ([closeBtn isKindOfClass:[UIButton class]]) {
		[(UIButton *)closeBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
		return YES;
	}
	// 自定义控件：直接触发它绑定的 tap 手势 target/action
	for (UIGestureRecognizer *gr in closeBtn.gestureRecognizers) {
		if (![gr isKindOfClass:[UITapGestureRecognizer class]] || !gr.enabled) continue;
		id target = nil;
		SEL sel = HBGestureAction(gr, &target);
		if (target && sel) {
			((void (*)(id, SEL, id))objc_msgSend)(target, sel, gr);
			return YES;
		}
	}
	return NO;
}

// 小红书笔记评论区适配器（4.0.23.50）：
// 日志确认评论区 visTop=XYOldNoteModule.NoteCommentInterface，
// 屏幕上有关闭按钮 accessibilityLabel=关闭评论区（y=213，不在顶部导航区，通用 topbar 不点）。
// 第一次按键先收键盘（通用链处理），第二次按键点此按钮关闭评论区回到视频页，
// 避免直接 pop nav 跳回视频流主页。
static BOOL HBXHSCommentClose(UIViewController *visTop, UIWindow *kw) {
	NSString *topName = NSStringFromClass([visTop class]);
	if (![topName containsString:@"NoteComment"] || !kw) return NO;
	NSMutableArray *stack = [NSMutableArray arrayWithObject:kw];
	int guard = 0;
	UIControl *closeBtn = nil;
	while (stack.count && guard++ < 3000) {
		UIView *v = stack.lastObject; [stack removeLastObject];
		if (v.hidden || v.alpha < 0.01 || !v.userInteractionEnabled) continue;
		if ([v isKindOfClass:[UIControl class]]) {
			NSString *label = v.accessibilityLabel ?: @"";
			if ([label containsString:@"关闭评论"] || [label containsString:@"收起评论"]) {
				closeBtn = (UIControl *)v;
				break;
			}
		}
		for (UIView *sub in v.subviews) [stack addObject:sub];
	}
	if (!closeBtn) { HBAppLog(@"-> xhs comment close: NOT FOUND"); return NO; }
	HBAppLog(@"-> xhs comment close btn %@ label=%@", NSStringFromClass([closeBtn class]), closeBtn.accessibilityLabel);
	HBPostStage(@"xhs-comment-close");
	[closeBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
	return YES;
}

// 4.0.23.48 诊断：列出小红书可见窗口左上角的小控件（图片/视频关闭按钮候选）。
// 只读视图树，不做任何 hook，也不模拟触摸。
static void HBLogXHSTopControls(void) {
	NSMutableArray *lines = [NSMutableArray array];
	for (UIWindow *w in HBAllWindows()) {
		if (w.hidden || w.alpha < 0.01) continue;
		NSMutableArray *stack = [NSMutableArray arrayWithObject:w];
		int guard = 0;
		while (stack.count && guard++ < 3000) {
			UIView *v = stack.lastObject; [stack removeLastObject];
			if (v.hidden || v.alpha < 0.01) continue;
			if ([v isKindOfClass:[UIControl class]]) {
				CGRect f = [v convertRect:v.bounds toView:w];
				if (f.origin.x >= -5 && f.origin.x < 120 && f.origin.y >= -5 && f.origin.y < 120 &&
				    f.size.width >= 16 && f.size.width <= 90 && f.size.height >= 16 && f.size.height <= 90) {
					[lines addObject:[NSString stringWithFormat:@"%@ f=%.0f,%.0f %.0fx%.0f",
					                  NSStringFromClass([v class]), f.origin.x, f.origin.y,
					                  f.size.width, f.size.height]];
				}
			}
			for (UIView *sub in v.subviews) [stack addObject:sub];
		}
	}
	HBAppLog(@"topctrl count=%lu %@", (unsigned long)lines.count,
	         [lines componentsJoinedByString:@" | "]);
}

static void HBHandle(void) {
	BOOL sbSpecialOff = gNoSpecialReq;
	gNoSpecialReq = NO; // 即使被去抖丢掉也不残留到下一次请求
	dispatch_async(dispatch_get_main_queue(), ^{
		NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
		if (now - gLastHandle < 0.6) return;          // 去抖，避免一次退多级（恢复 3.19 原值）
		gLastHandle = now;
		UIApplication *app = [UIApplication sharedApplication];
		if (!app || app.applicationState != UIApplicationStateActive) return;
		BOOL systemApp = [[NSBundle mainBundle].bundleIdentifier hasPrefix:@"com.apple."];
		NSString *bidNow = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
		BOOL specialOn = HBSpecialEnabled(); // 小黑屋开关：关掉后跳过所有特殊适配
		if (sbSpecialOff) specialOn = NO;    // SB 已经确认开关关闭，优先采用
		// 4.6：实际 iPad 抖音 bundle id 是 com.ss.iphone.ugc.Aweme（大写 A），
		// containsString:@"aweme" 大小写敏感，之前一直 NO，专属分支从未执行。
		NSString *bidLow = [bidNow lowercaseString];
		BOOL douyinApp = [bidLow containsString:@"aweme"] || [bidLow containsString:@"douyin"];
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
		// 4.0.23.48 诊断：小红书每次请求打印 VC 链和左上角控件，定位视频浮层结构。
		if ([bidNow containsString:@"xingin"]) {
			NSMutableArray *chain = [NSMutableArray array];
			UIViewController *c = visTop;
			for (int i = 0; c && i < 8; i++) {
				[chain addObject:NSStringFromClass([c class])];
				c = c.presentedViewController ?: c.parentViewController;
			}
			HBAppLog(@"vcchain %@", [chain componentsJoinedByString:@" > "]);
			HBLogXHSTopControls();
		}

		if (nativeOnly) {
			if (HBBackWithRecovery(visTop)) { HBPostStage(@"pop"); return; }
			HBPostStage(@"native-none");
			return;
		}
		// 4.2：小红书看图/视频浮层、抖音评论面板、QQ 聊天键盘都是「一层一层退」的语义，
		// 原生 pop 会跨层跳级（平板「原生优先」下小红书图片两级/视频回主屏、QQ 跳过收键盘、
		// 抖音评论面板关不掉）。让这些有特殊适配的 App 跳过这条原生优先分支，
		// 交给下面的键盘两步 / 专属适配器逐层返回；其他 App 行为不变。
		// 4.4：iPad 上的 QQ 是 com.tencent.mqq（手机是 com.tencent.mobileqq），必须一起识别，
		// 否则 QQ 走不到专属链、也进不了小黑屋清单。
		BOOL mqqApp = [bidNow containsString:@"mqq"] || [bidNow containsString:@"mobileqq"] ||
		              [bidNow containsString:@"com.tencent.tim"];
		BOOL isPad = HBIsIPadDevice();
		if (mqqApp || douyinApp) {
			HBAppLog(@"device idiom=%ld model=%@ isPad=%d screen=%.0fx%.0f",
			         (long)[UIDevice currentDevice].userInterfaceIdiom,
			         [[UIDevice currentDevice] model] ?: @"?", isPad ? 1 : 0,
			         [UIScreen mainScreen].bounds.size.width,
			         [UIScreen mainScreen].bounds.size.height);
		}
		BOOL specialSkipPreferNative = [bidNow containsString:@"xingin"] || douyinApp || mqqApp;
		if (preferNative && !specialSkipPreferNative && HBBackWithRecovery(visTop)) { HBPostStage(@"pop-native-first"); return; }

		// 4.3 键盘两步返回：第一次只收键盘并记录时间；3 秒内的第二次按键无论键盘检测
		// 是否仍为真，都强制走返回链。解决 iPad QQ「键盘能收但第二次不返回」——
		// 根因是收键盘通知晚到把 gKbd 置回 YES / 残留第一响应者让检测一直为真。
		NSTimeInterval nowTs = [NSProcessInfo processInfo].systemUptime;
		BOOL kbdTwoStepWindow = (gKbdDismissAt > 0 && (nowTs - gKbdDismissAt) < 3.0);
		if (HBKeyboardOnScreen() && !kbdTwoStepWindow) {
			HBForceDismissKeyboard(kw);
			gKbd = NO;
			gKbdDismissAt = nowTs;
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
			               dispatch_get_main_queue(), ^{ gKbd = NO; }); // 延迟再清一次，防止收键盘通知晚到又置回 YES
			HBPostStage(@"kbd");
			return; // 第一次只收键盘；第二次再执行返回（用户期望的两步行为）
		}
		if (kbdTwoStepWindow) {
			gKbdDismissAt = 0; // 消费掉时间窗口，本次一定走返回
			HBPostStage(@"kbd-done");
		}
		// 小黑屋开关关闭后，小红书只走原生返回链：
		// 不点图片/关闭控件、不 dismiss 浮层、不做 fail-close，开关才是真开关。
		if ([bidNow containsString:@"xingin"] && !specialOn) {
			HBAppLog(@"special off -> native only");
			if (HBPopNavChain(visTop)) { HBPostStage(@"pop"); return; }
			HBPostStage(@"none");
			return;
		}
		if ([bidNow containsString:@"coolapk"]) {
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
		// 4.5 QQ 聊天页诊断：RichBoard 容器上按返回走 none，记录父链确认该摘除哪一层（只读，不改行为）。
		if (mqqApp && [[NSStringFromClass([visTop class]) lowercaseString] containsString:@"richboard"]) {
			NSMutableArray *chain = [NSMutableArray array];
			UIViewController *c = visTop;
			for (int i = 0; c && i < 10; i++) {
				[chain addObject:NSStringFromClass([c class])];
				c = c.parentViewController ?: c.presentingViewController;
			}
			HBAppLog(@"qq richboard chain=%@", [chain componentsJoinedByString:@" > "]);
		}
		// 4.5 抖音评论面板：关闭按钮在竖屏 y≈340，且是 Swift 自定义控件；
		// 只在 iPad 侧启用，手机端已验证正常的链路完全不动。
		// 5.4：抖音评论区图片关闭，借用小红书左上角关闭按钮 + 浮层 dismiss 思路。
		// 图片覆盖在评论面板上时，必须先关图片，否则评论点对会抢先命中。
		if (isPad && specialOn && douyinApp && HBDouyinImageClose(visTop, pres, kw)) return;
		if (specialOn && douyinApp && HBTriggerAppTapGesture()) { HBAppLog(@"-> douyin image first"); HBPostStage(@"gesture"); return; }
		if (isPad && specialOn && douyinApp && HBDouyinCommentClose(visTop, pres, kw)) {
			HBPostStage(@"dy-comment-close");
			return;
		}
		// 4.4 QQ 聊天页：iPad 上是 childViewController 浮层，按钮点对无效，
		// 直接关闭浮层 VC（close selector + remove-from-parent），绕开按钮点击。
		// 5.1：抖音评论面板从这里移除——5.0 的 removeFromParent 破坏了抖音组件复用状态，
		// 再打开评论区变成静态图片/白屏。抖音统一走上面的点对关闭按钮 + 下面的 X 检测，
		// 和手机端一样让 App 自己清理状态。仅 QQ 保留 VC 强摘。
		if (isPad && specialOn && mqqApp) {
			if (HBCloseOverlayVC(pres, @"pres") || HBCloseOverlayVC(visTop, @"visTop")) {
				// 4.8：QQ 聊天页改成一次返回：浮层摘掉后紧接着关掉聊天 VC 回主界面。
				HBQQChatClose(nil, kw);
				HBPostStage(@"overlay-close");
				return;
			}
		}
		// 5.5 iPad QQ 二级页面（群详情/群文件等）：不是聊天页，不能用 HBQQChatClose 的
		// 全局聊天 VC 顶替（会点对失败还 return YES 挡住兜底）。这里用放宽的自绘返回控件
		// 点对 + pop 兜底。判定：当前顶层类名不含 Chat/RichBoard 即视为二级页。
		if (isPad && specialOn && mqqApp && visTop) {
			NSString *topCls = NSStringFromClass([visTop class]);
			BOOL topIsChatCls = ([topCls containsString:@"AIORichBoard"] ||
			                     [topCls containsString:@"AIOChat"] ||
			                     [topCls containsString:@"ChatViewController"]);
			if (!topIsChatCls) {
				BOOL qqLandscape = UIInterfaceOrientationIsLandscape(
				    [UIApplication sharedApplication].statusBarOrientation);
				BOOL hit = qqLandscape ? HBQQSecondaryBack(visTop, kw)
				                       : HBQQPhoneStyleBack(visTop, kw);
				if (hit) {
					HBPostStage(qqLandscape ? @"qq-secondary" : @"qq-phone-style");
					return;
				}
			}
		}
		// 4.5 iPad QQ 聊天页：浮层已摘掉但 RichBoard 还在、按返回无反应时，关掉聊天 VC 回消息列表。
		if (isPad && specialOn && mqqApp && HBQQChatClose(visTop, kw)) {
			HBPostStage(@"qq-chat-close");
			return;
		}
		// 5.3：图片关闭已提到抖音评论关闭之前（见上），这里不再重复。
		// 抖音：优先找屏幕上的 X 关闭按钮（平板分屏评论面板类名不含 comment，且 HBCommentPanelClose
		// 可能对 comment 面板点了非关闭控件却返回 YES，导致评论关不掉）——X 优先，再走面板识别。
		if (specialOn && douyinApp && HBDouyinFindCloseX(kw)) { HBAppLog(@"-> douyin X close"); HBPostStage(@"x-close"); return; }
		BOOL panelClosed = (specialOn && douyinApp) ? HBCommentPanelClose(kw, visTop, pres) : NO;
		if (panelClosed) { HBPostStage(@"panel-hit"); return; }
		HBAppLog(@"req %@ kw=%@ visTop=%@ visNav=%@(%lu) pres=%@",
		         [NSBundle mainBundle].bundleIdentifier,
		         kw ? NSStringFromClass([kw class]) : @"nil",
		         visTop ? NSStringFromClass([visTop class]) : @"nil",
		         visNav ? NSStringFromClass([visNav class]) : @"nil",
		         visNav ? (unsigned long)visNav.viewControllers.count : 0UL,
		         pres ? NSStringFromClass([pres class]) : @"nil");
		// 小红书看图专属适配（最优先）：GalleryViewInterface 的左上角关闭按钮。
		// 基于运行时日志确认的结构，不硬存 target；失败则继续走通用链。
		if (specialOn && [bidNow containsString:@"xingin"] && HBXHSGalleryClose(pres ?: visTop, kw)) {
			HBAppLog(@"-> xhs gallery closed");
			return;
		}
		// 小红书视频浮层（4.0.23.49）：XYVFFloatingViewController + 左上角 XYInstantButton。
		if (specialOn && [bidNow containsString:@"xingin"] && HBXHSVideoClose(pres ?: visTop, kw)) {
			HBAppLog(@"-> xhs video closed");
			return;
		}
		// 小红书笔记评论区（4.0.23.50）：点「关闭评论区」按钮回视频页，先收键盘再关评论两步走，
		// 避免漏到 pop nav 一次跳回视频流主页。
		if (specialOn && [bidNow containsString:@"xingin"] && HBXHSCommentClose(visTop, kw)) {
			HBAppLog(@"-> xhs comment closed");
			return;
		}
		// 图片优先：全屏看图浮层（小红书/朋友圈/酷安等）先点一下关闭，避免漏到 pop 跳两级。
		// HBTriggerAppTapGesture 内部只认图片浏览器特征，识别不到会返回 NO，不会误伤正常页面。
		if (!systemApp && HBTriggerAppTapGesture()) {
			HBAppLog(@"-> generic image tap first");
			HBPostStage(@"gesture");
			return;
		}
		// 通用 X 检测已删除：4.0.23.27 为小红书加的通用 X 检测会让 QQ 等 App 误走
		// x-close 乱点控件、破坏原本正常的返回（4.0.23.25 无此检测、QQ 正常）。
		// 小红书看图改由 HBXHSGalleryClose 精准适配器处理。
		// 直接 dismiss 看图浮层 VC（比点按钮稳）：小红书等 App 看图浮层用自定义响应链，
		// 点 X 无效，但对浮层 VC 本身 dismiss 一定生效。仅非系统 App、非抖音。
		if (specialOn && !systemApp && !douyinApp && [bidNow containsString:@"xingin"]) {
			UIViewController *viewer = HBFindMediaViewerVC(visTop, kw) ?: HBFindMediaViewerVC(kw.rootViewController, kw);
			if (viewer) {
				HBAppLog(@"-> dismiss media viewer %@", NSStringFromClass([viewer class]));
				HBPostStage(@"viewer-dismiss");
				[viewer.presentingViewController dismissViewControllerAnimated:YES completion:nil];
				return;
			}
		}
		// 4.5.2 酷安连跳修复（机械版同款）：酷安详情页的 App 返回控件会直接跳回主列表。
		// 图片浮层仍由上面的 HBTriggerAppTapGesture 先处理；其余情况一律先 pop 导航栈一级。
		if (specialOn && [bidNow containsString:@"coolapk"] && HBPopNavChain(visTop)) {
			HBAppLog(@"-> coolapk pop nav first");
			HBPostStage(@"pop-nav-first");
			return;
		}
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
		// 普通 presented 控制器（微信朋友圈看图 WCImageFullScreenViewController 这类不在导航容器里的）
		if (pres && pres.presentingViewController && !pres.isBeingDismissed && !HBIsOverlayVC(pres)) {
			HBAppLog(@"-> dismiss presented %@", NSStringFromClass([pres class]));
			HBPostStage(@"dismiss-presented");
			[pres.presentingViewController dismissViewControllerAnimated:YES completion:nil];
			return;
		}
		// 兜底优先于点控件：点错控件会消费掉请求
		if (visTop && HBFallbackDirectPresented(visTop)) { HBAppLog(@"-> fallback direct"); HBPostStage(@"dismiss"); return; }
		// 4.4：iPad QQ/抖音的按钮是 Swift 自定义控件，sendActions 点了没反应（QQ 还误弹分享面板），
		// 且点对返回 YES 会把后面的 dismiss/pop 兜底挡住。跳过点对，交给下面的 dismiss/pop。
		BOOL skipTopbarTap = isPad && (mqqApp || douyinApp);
		if (!skipTopbarTap && HBTapBackControl()) { HBAppLog(@"-> tapped"); HBPostStage(@"topbar"); return; }
		if (pres && pres.presentingViewController && !pres.isBeingDismissed) {
			HBAppLog(@"-> dismiss %@", NSStringFromClass([pres class]));
			HBPostStage(@"dismiss-pres");
			[pres.presentingViewController dismissViewControllerAnimated:YES completion:nil];
			return;
		}
		// fail-close（小红书）：看图浮层识别不到时禁止兜底 pop，避免一次 pop 连带关掉详情页。
		// 宁可让用户再按一次，也不误退。仅对小红书生效，不影响其他 App。
		if (specialOn && [bidNow containsString:@"xingin"] && HBLooksLikeMediaOverlay(visTop, kw)) {
			HBAppLog(@"-> fail-close: media overlay, skip pop");
			HBPostStage(@"fail-close");
			return;
		}
		// 最内层导航栈；不可 pop（count==1）时沿父链继续找（设置：通用页内层栈只有 1 层）
		if (HBBackWithRecovery(visTop)) { HBPostStage(@"pop"); return; }
		// 4.5.2 兜底：沿 parent 链仍找不到导航栈时，全局 DFS 找可 pop 的栈，
		// 避免退化成 dismiss 整个页面导致跳级（机械版跳级修复第 3 点）。
		if (kw.rootViewController && HBPopNavDFS(kw.rootViewController)) { HBPostStage(@"pop-dfs"); return; }
		if (pres && HBCloseSelectors(pres)) { HBAppLog(@"-> close pres"); HBPostStage(@"close-pres"); return; }
		// 4.9 iPad QQ 兜底：设置/群文件/聊天信息/动态页管理等页面 nav 栈深 1，pop 无效；
		// 直接找顶部“返回”控件的真实 target/action（过滤 share）。
		if (isPad && specialOn && mqqApp && HBQQFireBackControl(kw)) {
			HBAppLog(@"-> qq generic back control");
			HBPostStage(@"qq-back");
			return;
		}
		// 5.1 iPad QQ：再走手机端同款的点对返回控件（遍历所有 window，覆盖独立 window 里的
		// QUINavIconButton），已过滤负坐标隐藏控件避免误弹分享。手机端一直用这条，行为一致。
		if (isPad && specialOn && mqqApp && HBTapBackControl()) {
			HBAppLog(@"-> qq topbar tap (phone-style)");
			HBPostStage(@"qq-topbar");
			return;
		}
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

// 4.5.1 窗口自检：本机是「真实前台 App」才执行返回。
// 辅助触控/输入法/悬浮窗等系统浮层进程也被 com.apple.UIKit filter 注入，
// 它们的 keyWindow 层级高于普通 App 主窗口，靠这个特征把它们挡在返回链外。
// 用窗口特征判断而非进程名黑名单，对未来任何浮层进程都有效。
static BOOL HBIsRealForegroundApp(void) {
	UIApplication *app = [UIApplication sharedApplication];
	if (!app || app.applicationState != UIApplicationStateActive) return NO;
	UIWindow *kw = HBGetActiveKeyWindow();
	if (!kw) return NO;
	if (kw.windowLevel > UIWindowLevelNormal + 1) return NO;  // 系统浮层，不是普通 App 主窗口
	return YES;
}

static void HBCallback(CFNotificationCenterRef c, void *o, CFNotificationName n, const void *obj, CFDictionaryRef u) {
	if (!HBIsRealForegroundApp()) return;
	HBHandle();
}

// SB 用专用通知名传递「小黑屋关闭」，Darwin 通知不能带 userInfo，只能编码在名字里。
static void HBCallbackNoSpecial(CFNotificationCenterRef c, void *o, CFNotificationName n, const void *obj, CFDictionaryRef u) {
	if (!HBIsRealForegroundApp()) return;
	gNoSpecialReq = YES;
	HBAppLog(@"SB says special OFF");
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
		// 4.5.1 定向通知：只监听发给本 App bid 的名字，其它进程收不到发给本 App 的请求。
		NSString *dirName = [@"com.dafeiyu.homeback.backreq" stringByAppendingFormat:@".%@", bg];
		NSString *dirNoSpecial = [@"com.dafeiyu.homeback.backreq.nospecial" stringByAppendingFormat:@".%@", bg];
		CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, HBCallback,
		                                (__bridge CFStringRef)dirName, NULL,
		                                CFNotificationSuspensionBehaviorDeliverImmediately);
		CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, HBCallbackNoSpecial,
		                                (__bridge CFStringRef)dirNoSpecial, NULL,
		                                CFNotificationSuspensionBehaviorDeliverImmediately);
		// 裸名兼容：SB 偶尔拿不到 frontmost 会回退裸名，保留监听 + 窗口自检兜底。
		CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, HBCallback,
		                                CFSTR("com.dafeiyu.homeback.backreq"), NULL,
		                                CFNotificationSuspensionBehaviorDeliverImmediately);
		CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, HBCallbackNoSpecial,
		                                CFSTR("com.dafeiyu.homeback.backreq.nospecial"), NULL,
		                                CFNotificationSuspensionBehaviorDeliverImmediately);
		// 注入命中标记：报告里没有这条就说明该 App 的 dylib 没被加载（filter 未命中或隐根黑名单）。
		HBRecordDiagEvent(@"app-loaded", bg, @"App 侧 dylib 已注入");
		HBNotifySBInjected(); // 回传 SB：本 App 已注入（第三方沙盒写不了诊断域时用）
	}
}
