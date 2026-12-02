// HomeBackRing 4.0 — 已安装 App 发现（LSApplicationWorkspace）

#import <UIKit/UIKit.h>

@interface HBAppRecord : NSObject
@property (nonatomic, copy) NSString *bundleId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *type;      // User / System / ...
@end

@interface HBAppScanner : NSObject
+ (instancetype)sharedScanner;
- (void)refresh;
- (NSArray<HBAppRecord *> *)allApps;
- (HBAppRecord *)recordForBundleId:(NSString *)bundleId;
- (NSString *)displayNameForBundleId:(NSString *)bundleId;
- (UIImage *)iconForBundleId:(NSString *)bundleId;
@end
