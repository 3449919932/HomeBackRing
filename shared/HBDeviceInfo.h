// 设备信息：Home 键类型判定（Tweak 与设置页共用，避免两处不一致）
#import <Foundation/Foundation.h>

@interface HBDeviceInfo : NSObject
// hw.machine 原始值，如 iPhone10,1
+ (NSString *)machineIdentifier;
// 是否固态压感 Home 键（iPhone 7/8/SE2/SE3 等，支持碰环）
+ (BOOL)isSolidHomeDevice;
// 是否机械 Home 键（自动识别用）；非固态且有 Home 键视为机械
+ (BOOL)hasMechanicalHome;
@end
