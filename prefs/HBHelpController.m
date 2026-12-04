#import "HBHelpController.h"

@implementation HBHelpController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"使用说明";
	self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

	UITextView *tv = [[UITextView alloc] initWithFrame:self.view.bounds];
	tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	tv.editable = NO;
	tv.selectable = YES;
	tv.alwaysBounceVertical = YES;
	tv.backgroundColor = [UIColor systemGroupedBackgroundColor];
	tv.textContainerInset = UIEdgeInsetsMake(16, 16, 32, 16);
	tv.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
	tv.text = @"HomeBackRing 使用说明\n\n"
	@"【首页菜单】\n"
	@"快速设置：总开关与返回行为都在这里。\n"
	@"应用管理：直接进入 App 列表，可搜索、切换系统 App 显示。\n"
	@"广告跳过：独立模块，按场景开关。\n"
	@"诊断与日志：自检、记录、导出报告。\n"
	@"高级：导入导出、恢复默认、重启 SpringBoard。\n"
	@"使用说明：就是本页。\n\n"
	@"【功能】\n"
	@"固态 / 压感 Home 键：手指完整覆盖金属环 + 中间位置后松手 = 返回上一级。\n"
	@"机械 Home 键：短按（小于 0.35 秒）= 返回上一级；长按 = 回主页（拦掉 Siri）；锁屏时短按 = 进主页。\n"
	@"键盘弹出时先收键盘；正常按压、双击多任务、长按等系统操作保持原生。\n"
	@"若识别到开屏广告，会先尝试点击跳过，不再执行返回。\n\n"
	@"【设备要求】\n"
	@"固态 / 压感 Home 键（碰环）：iPhone 7 / 8 / 8 Plus、iPhone SE 2 / SE 3。\n"
	@"机械 Home 键（短按）：iPhone 5s / 6 / 6s / SE 1、iPad 5 / 6 / 7 / 8 / 9。\n"
	@"插件自动识别设备类型；识别错了到「快速设置 → Home 键识别」手动强制指定（改完需重启 SpringBoard）。\n"
	@"全面屏机型（iPhone X 及以后）没有 Home 键，不适用。\n\n"
	@"【系统】\n"
	@"iOS 15.0 及以上；实测 iPhone SE3 / iOS 16.1 / rootless 与 roothide。\n\n"
	@"【快速设置】\n"
	@"启用碰环返回：关闭后碰环 / 机械短按都不再发送返回请求。\n"
	@"Home 键识别：自动识别 / 强制机械按压 / 强制碰环轻触，改完需重启 SpringBoard。\n"
	@"原生优先：先尝试导航栈 pop，失败再走通用返回链。\n"
	@"未知 App 安全模式：未配置过的 App 碰环什么都不做。\n"
	@"返回模式：通用（全部 App 生效）/ 仅已配置 App 生效。\n"
	@"广告跳过入口：进入独立模块设置。\n\n"
	@"【应用管理】\n"
	@"打开即是已安装 App 列表，支持按名称或 Bundle ID 搜索，可切换显示系统 App。\n"
	@"点进某个 App 可设置：返回策略、页面级规则、适配器开关，以及是否关闭该 App 的广告跳过。\n"
	@"不想让某个 App 响应碰环，把返回策略改成「禁用」。列表里没有的 App 可用高级页的手动添加（或在应用管理里添加）配置 Bundle ID。\n\n"
	@"【广告跳过】\n"
	@"独立模块，共 7 类场景：开屏、插屏/弹窗、广告结束页、信息流、激励视频、视频贴片、网页广告。\n"
	@"每类都写明识别依据、应对方法与误触风险；高风险场景默认关闭。\n"
	@"只点击明确可识别的跳过/关闭控件，不会关闭广告控制器；登录、授权、支付、看图浮层永不处理。\n"
	@"命中或禁用的场景会写入诊断记录，可在诊断与日志里查看。\n\n"
	@"【诊断与日志】\n"
	@"功能自检：检查设备 Home 键类型、插件文件、偏好读写，并可运行热加载、存储、键盘收起、导航返回测试。\n"
	@"碰环 / 广告记录：查看最近事件与广告跳过命中，单条可左滑删除或一键清空。\n"
	@"诊断模式只观察不动作：记录哪个 App、哪个页面、落在哪一步。\n"
	@"分享诊断报告：导出文本（含异常堆栈），反馈闪退时附上。\n\n"
	@"【高级】\n"
	@"导入 / 导出配置 plist；恢复默认设置；重启 SpringBoard。\n\n"
	@"【常见问题】\n"
	@"1. 返回没反应：确认机型支持（固态碰环 / 机械短按）、插件已启用、该 App 的返回策略不是「禁用」；机械机确认没锁屏。\n"
	@"2. 一次退多级：通常是 App 自身导航结构特殊；可在该 App 详情里改为「仅原生」。\n"
	@"3. 指纹 / 支付误触发：认证期间会自动跳过；如仍出现请打开诊断并反馈。\n"
	@"4. 设置不生效：配置通过 Darwin 通知即时生效；异常时用功能自检确认，或重启 SpringBoard。\n\n"
	@"【反馈时请提供】\n"
	@"反馈邮箱：3449919932@qq.com（在「诊断与日志」里可直接点击发信）。\n"
	@"1. 机型与 iOS 版本；\n"
	@"2. 越狱环境（rootless / roothide）与包管理器；\n"
	@"3. 问题发生的 App 与具体操作；\n"
	@"4. 复现步骤与期望结果；\n"
	@"5. 用「分享诊断报告」导出的文本（含异常堆栈）。\n\n"
	@"【卸载】\n"
	@"在包管理器里卸载 HomeBackRing 后 respring，系统恢复原生行为。\n\n"
	@"【已知限制】\n"
	@"部分 App 的自定义浮层依赖私有实现，可能无法关闭或表现不稳定；\n"
	@"Flutter / 自绘导航 App 可能不返回；个别反越狱检测 App 可能闪退。\n";
	[self.view addSubview:tv];
}

@end
