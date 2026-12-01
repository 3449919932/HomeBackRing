#import <UIKit/UIKit.h>
#import <AudioToolbox/AudioServices.h>

extern "C" void AudioServicesPlaySystemSoundWithVibration(SystemSoundID inSystemSoundID, id unknown, NSDictionary *options);

@interface SBMainSwitcherViewController : UIViewController
+(id)sharedInstance;
-(BOOL)toggleSwitcherNoninteractively;
-(BOOL)toggleSwitcherNoninteractivelyWithSource:(NSInteger)arg1;
-(BOOL)toggleMainSwitcherNoninteractivelyWithSource:(NSInteger)arg1 animated:(BOOL)arg2;
@end

@interface SBReachabilityManager : NSObject
+(id)sharedInstance;
-(void)toggleReachability;
@end

@interface SpringBoard : UIApplication
-(void)_simulateHomeButtonPressWithCompletion:(id)arg1;
-(void)_simulateHomeButtonPress;
-(id)_accessibilityTopDisplay;
-(id)_accessibilityFrontMostApplication;
@end

@interface SBSystemGestureManager : NSObject
-(id)display;
@end

@interface FBSystemGestureManager : NSObject
+(id)sharedInstance;
-(void)addGestureRecognizer:(id)arg1 toDisplay:(id)arg2;
-(void)addGestureRecognizer:(id)arg1 toDisplayWithIdentity:(id)arg2;
@end

@interface _UISystemGestureManager : NSObject
+(id)sharedInstance;
-(void)addGestureRecognizer:(id)arg1 toDisplayWithIdentity:(id)arg2;
@end

@interface UIHBClickGestureRecognizer : UIGestureRecognizer
-(void)setClickCount:(NSInteger)arg1;
@end

@interface SBHBDoubleTapUpGestureRecognizer : UIHBClickGestureRecognizer
@end

@interface SBHomeHardwareButtonGestureRecognizerConfiguration : NSObject
@property (retain, nonatomic) UIHBClickGestureRecognizer *singleTapGestureRecognizer;
@property (retain, nonatomic) UILongPressGestureRecognizer *longTapGestureRecognizer;
@property (retain, nonatomic) UILongPressGestureRecognizer *tapAndHoldTapGestureRecognizer;
@property (retain, nonatomic) UILongPressGestureRecognizer *vibrationGestureRecognizer;
@property (retain, nonatomic) UIHBClickGestureRecognizer *initialButtonDownGestureRecognizer;
-(id)doubleTapUpGestureRecognizer;
-(SBSystemGestureManager *)systemGestureManager;
@end

@interface SBHomeHardwareButton : NSObject <UIGestureRecognizerDelegate>
-(id)gestureRecognizerConfiguration;
-(void)doHome;
-(void)doSwitcher;
-(void)doReachability;
-(void)doSiri;
-(void)hbAdd:(id)g config:(id)configuration;
-(void)createSingleTapGestureRecognizerWithConfiguration:(id)arg1;
-(void)createLongTapGestureRecognizerWithConfiguration:(id)arg1;
-(void)createTapAndHoldGestureRecognizerWithConfiguration:(id)arg1;
-(void)createVibrationGestureRecognizerWithConfiguration:(id)arg1;
@end

@interface SBAssistantController : NSObject
+(BOOL)isAssistantVisible;
+(id)sharedInstance;
-(BOOL)handleSiriButtonDownEventFromSource:(NSInteger)arg1 activationEvent:(NSInteger)arg2;
-(void)handleSiriButtonUpEventFromSource:(NSInteger)arg1;
-(void)dismissPluginForEvent:(NSInteger)arg1;
@end

@interface SBBacklightController : NSObject
+(id)sharedInstance;
-(BOOL)screenIsOn;
@end
