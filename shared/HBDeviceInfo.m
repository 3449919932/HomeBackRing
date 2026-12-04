// Home 键类型判定：以 hw.machine 机型白名单为准（与功能自检页一致）
#import "HBDeviceInfo.h"
#import <sys/sysctl.h>

@implementation HBDeviceInfo

+ (NSString *)machineIdentifier {
	size_t size = 0;
	if (sysctlbyname("hw.machine", NULL, &size, NULL, 0) != 0 || size == 0) return @"";
	char *buf = (char *)malloc(size + 1);
	if (!buf) return @"";
	memset(buf, 0, size + 1);
	if (sysctlbyname("hw.machine", buf, &size, NULL, 0) != 0) { free(buf); return @""; }
	NSString *result = [NSString stringWithUTF8String:buf] ?: @"";
	free(buf);
	return result;
}

+ (BOOL)isSolidHomeDevice {
	NSString *machine = [self machineIdentifier];
	// iPhone 7/8/8Plus (A10/A11) 与 SE2/SE3 为固态压感 Home 键
	NSSet *solid = [NSSet setWithArray:@[
		@"iPhone9,1", @"iPhone9,2", @"iPhone9,3", @"iPhone9,4",
		@"iPhone10,1", @"iPhone10,2", @"iPhone10,4", @"iPhone10,5",
		@"iPhone12,8", @"iPhone14,6", @"iPhone14,7"
	]];
	return [solid containsObject:machine];
}

+ (BOOL)hasMechanicalHome {
	NSString *machine = [self machineIdentifier];
	if (!machine.length) return NO;
	// 固态压感 → 非机械
	if ([self isSolidHomeDevice]) return NO;
	// Face ID 机型（iPhone X 及之后，无 Home 键）→ 非机械
	if ([machine hasPrefix:@"iPhone"]) {
		NSRange comma = [machine rangeOfString:@","];
		NSString *num = comma.location != NSNotFound
		    ? [machine substringWithRange:NSMakeRange(6, comma.location - 6)]
		    : [machine substringFromIndex:6];
		NSInteger model = [num integerValue];
		if (model >= 10) return NO; // iPhone10,3/10,6=X；>=10 均无 Home 键
		return model >= 6;          // 5s(6)/6(7)/6s(8)/SE1(8,4)
	}
	// iPad：有 Home 键的机械；iPad Pro 11"(2018, iPad8,x) 起无 Home 键
	if ([machine hasPrefix:@"iPad"]) {
		NSRange comma = [machine rangeOfString:@","];
		NSString *num = comma.location != NSNotFound
		    ? [machine substringWithRange:NSMakeRange(4, comma.location - 4)]
		    : [machine substringFromIndex:4];
		return [num integerValue] < 8;
	}
	return NO;
}

@end
