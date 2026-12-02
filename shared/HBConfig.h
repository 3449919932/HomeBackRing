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

@interface HBConfig : NSObject

+ (instancetype)sharedConfig;
- (void)reload;

@property (nonatomic, readonly) BOOL enabled;
@property (nonatomic, readonly) HBGlobalMode globalMode;
@property (nonatomic, readonly) BOOL preferNative;
@property (nonatomic, readonly) HBUnknownPolicy unknownPolicy;
@property (nonatomic, readonly) BOOL diagnosticsEnabled;
@property (nonatomic, readonly) NSDictionary<NSString *, NSDictionary *> *apps;   // bundleId -> profile
@property (nonatomic, readonly) NSArray<NSString *> *blacklist;

- (BOOL)isBlacklisted:(NSString *)bundleId;
- (nullable NSDictionary *)profileForBundle:(NSString *)bundleId;
- (HBAppMode)configuredModeForBundle:(NSString *)bundleId;
// 已解析：黑名单/禁用/全局模式/未知 App 策略/页面规则全部算进去
- (HBAppMode)effectiveModeForBundle:(NSString *)bundleId;
- (HBAppMode)modeForBundle:(NSString *)bundleId pageKey:(nullable NSString *)pageKey;
- (BOOL)adapterEnabled:(NSString *)adapter forBundle:(NSString *)bundleId;

// 设置页写配置用（写入 cfprefsd 并广播 Darwin 通知）
+ (id _Nullable)configValueForKey:(NSString *)key;
+ (void)setConfigValue:(id _Nullable)value forKey:(NSString *)key;
+ (NSMutableDictionary *)mutableProfileForBundle:(NSString *)bundleId;
+ (void)setProfile:(NSDictionary *)profile forBundle:(NSString *)bundleId;
+ (void)removeProfileForBundle:(NSString *)bundleId;
+ (void)setBlacklist:(NSArray<NSString *> *)blacklist;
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
+ (NSString *)reportText;
+ (void)clear;
@end

NS_ASSUME_NONNULL_END
