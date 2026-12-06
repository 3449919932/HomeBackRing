// HomeBackRing 4.0 — 配置 / 诊断 公共层
// 被 SpringBoard 侧、App 侧、设置 Bundle 三处共同编译。
// 默认值刻意保持 3.19 行为：启用=YES、通用模式、未知 App 走通用策略。

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const HBConfigDomain;            // com.dafeiyu.homebackring
extern NSString *const HBConfigChangedDarwin;     // 配置变更 Darwin 通知名

// 适配器标识（配置里用字符串存，便于导入导出）
extern NSString *const HBAdapterNative;           // 收键盘 + 导航栈 pop（内置）
extern NSString *const HBAdapterModal;            // dismiss 被 present 的导航容器
extern NSString *const HBAdapterImageTap;         // 全屏看图浮层 tap
extern NSString *const HBAdapterTopBarBack;       // 顶部导航区返回按钮
extern NSString *const HBAdapterWeChatPhoto;      // 4.1 预留
extern NSString *const HBAdapterWeChatChat;       // 4.1 预留
extern NSString *const HBAdapterCoolapk;          // 4.1 预留
extern NSString *const HBAdapterDouyinComment;    // 4.1 预留

typedef NS_ENUM(NSInteger, HBGlobalMode) {
	HBGlobalModeGeneric = 0,        // 3.19 通用策略（默认）
	HBGlobalModeProfilesOnly = 1,   // 仅已配置 App 生效，其余不动
};

typedef NS_ENUM(NSInteger, HBAppMode) {
	HBAppModeInherit = 0,           // 跟随全局
	HBAppModeGeneric = 1,           // 3.19 通用策略
	HBAppModeNativeOnly = 2,        // 仅原生：收键盘 + pop 导航栈
	HBAppModeSafeStop = 3,          // 安全停止：什么都不做
	HBAppModeDisabled = 4,          // 该 App 完全禁用
};

typedef NS_ENUM(NSInteger, HBUnknownPolicy) {
	HBUnknownPolicyGeneric = 0,     // 未知 App 走通用策略（默认，等价 3.19）
	HBUnknownPolicySafeStop = 1,    // 未知 App 安全停止
};

NSString *HBStringFromAppMode(HBAppMode mode);
NSString *HBStringFromGlobalMode(HBGlobalMode mode);
NSString *HBStringFromUnknownPolicy(HBUnknownPolicy policy);
NSArray<NSString *> *HBAllAdapters(void);

// 广告场景键（设置页与 App 侧共用同一组字符串）
extern NSString *const HBAdScenarioSplash;
extern NSString *const HBAdScenarioInterstitial;
extern NSString *const HBAdScenarioEndcard;
extern NSString *const HBAdScenarioFeed;
extern NSString *const HBAdScenarioReward;
extern NSString *const HBAdScenarioVideo;
extern NSString *const HBAdScenarioWeb;
// 每个场景的标题、识别依据、应对方法、风险等级与默认开关。
NSArray<NSDictionary *> *HBAdScenarioDescriptions(void);

// 4.3 远程广告规则（设置页从 GitHub 拉取后写入 AdRules 配置键；App 侧读取并与内置规则合并）
extern NSString *const HBAdRulesURL;                 // 规则文件 raw 地址
NSDictionary *HBRemoteAdRules(void);                 // 读取已缓存规则，失败返回 nil
NSArray<NSString *> *HBAdTokensFor(NSString *key, NSArray<NSString *> *fallback); // 合并内置 + 远程 tokens

@interface HBConfig : NSObject

+ (instancetype)sharedConfig;
- (void)reload;

@property (nonatomic, readonly) BOOL enabled;
@property (nonatomic, readonly) HBGlobalMode globalMode;
@property (nonatomic, readonly) BOOL preferNative;
@property (nonatomic, readonly) HBUnknownPolicy unknownPolicy;
@property (nonatomic, readonly) BOOL diagnosticsEnabled;
@property (nonatomic, readonly) NSDictionary<NSString *, NSDictionary *> *apps;   // bundleId -> profile

- (nullable NSDictionary *)profileForBundle:(NSString *)bundleId;
- (HBAppMode)configuredModeForBundle:(NSString *)bundleId;
// 已解析：禁用/全局模式/未知 App 策略/页面规则全部算进去
- (HBAppMode)effectiveModeForBundle:(NSString *)bundleId;
- (HBAppMode)modeForBundle:(NSString *)bundleId pageKey:(nullable NSString *)pageKey;
- (BOOL)adapterEnabled:(NSString *)adapter forBundle:(NSString *)bundleId;

// 设置页写配置用（写入 cfprefsd 并广播 Darwin 通知）
+ (id _Nullable)configValueForKey:(NSString *)key;
+ (void)setConfigValue:(id _Nullable)value forKey:(NSString *)key;
+ (NSMutableDictionary *)mutableProfileForBundle:(NSString *)bundleId;
+ (void)setProfile:(NSDictionary *)profile forBundle:(NSString *)bundleId;
+ (void)removeProfileForBundle:(NSString *)bundleId;
+ (NSDictionary<NSString *, NSNumber *> *)adScenarios;
+ (BOOL)adScenarioEnabled:(NSString *)key;
+ (void)setAdScenario:(NSString *)key enabled:(BOOL)enabled;
+ (void)resetAdScenarios;
+ (void)resetAll;
+ (void)postSettingsChanged;

@end

// 诊断：只在 Diagnostics 开启时记录；存储走独立 cfprefsd 域，App 与设置页都能读写
@interface HBDiagnostics : NSObject
+ (BOOL)enabled;
+ (void)log:(NSString *)format, ... NS_FORMAT_FUNCTION(1, 2);
+ (void)recordEvent:(NSDictionary *)event;
+ (NSArray<NSDictionary *> *)recentEvents;
+ (NSArray<NSString *> *)recentLogLines;
+ (NSArray<NSDictionary *> *)recentExceptions;
+ (NSString *)reportText;
// 记录设置页捕获到的真实异常（不受诊断开关影响），供自检页/报告排查闪退。
+ (void)logException:(NSException *)exception context:(NSString *)context;
+ (void)clearExceptions;
+ (void)removeEventAtIndex:(NSUInteger)index;
+ (void)recordTestEvent;
+ (void)clearEvents;
+ (void)clear;
@end

// 内置特殊适配的 App 清单（设置页二级列表 + SB 侧开关通道共用）
// 每项：bid（默认展示/配置用）、name、detail（适配内容说明）、keys（bundle id 匹配词）
#ifdef __cplusplus
extern "C" {
#endif
NSArray<NSDictionary *> *HBSpecialAppProfiles(void);
BOOL HBIsSpecialAppBundle(NSString *bundleId);
NSDictionary *HBSpecialAppProfileForBundle(NSString *bundleId);
#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
