// 机械式 Home 键识别（源自 HomeBackRing 1.0，iPad 6 真机验证）
// 短按 -> 调用 backBlock 触发返回（由 4.0 App 侧执行）；长按 -> 回主页；拦 Siri。
#import <Foundation/Foundation.h>

@interface HBMechanicalHome : NSObject
// 设备是否具备机械 Home 键的运行时特征（存在 initialButtonDown: 等回调）
+ (BOOL)deviceHasMechanicalHome;
// 安装机械按压识别 hook；backBlock 在短按时被调用
+ (void)installWithBackBlock:(void (^)(void))backBlock;
@end
