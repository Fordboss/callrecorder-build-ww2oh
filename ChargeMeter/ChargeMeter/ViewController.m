#import "ViewController.h"
#import "BatteryReader.h"
#import <math.h>

@interface ViewController ()
@property(nonatomic, strong) UILabel *powerLabel;     // 大字功率
@property(nonatomic, strong) UILabel *stateLabel;     // 充电/放电/未接电
@property(nonatomic, strong) UILabel *adapterLabel;   // 充电器声明功率
@property(nonatomic, strong) UILabel *volLabel;
@property(nonatomic, strong) UILabel *curLabel;
@property(nonatomic, strong) UILabel *tempLabel;
@property(nonatomic, strong) UILabel *pctLabel;
@property(nonatomic, strong) UILabel *healthLabel;
@property(nonatomic, strong) UILabel *adapterInfoLabel;
@property(nonatomic, strong) UILabel *diagLabel;
@property(nonatomic) dispatch_source_t timer;
@property(nonatomic) NSUInteger tick;
@end

@implementation ViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.05 green:0.06 blue:0.09 alpha:1.0];
    self.title = @"充电功率检测";
    self.tick = 0;

    CGFloat w = self.view.bounds.size.width;
    CGFloat y = 24;

    // 状态
    self.stateLabel = [self labelAtY:y height:24 size:15 color:[UIColor lightGrayColor]];
    self.stateLabel.text = @"检测中…";
    y += 32;

    // 大字功率
    self.powerLabel = [self labelAtY:y height:110 size:76 color:[UIColor colorWithRed:0.35 green:0.92 blue:0.55 alpha:1.0]];
    self.powerLabel.text = @"--.- W";
    self.powerLabel.font = [UIFont boldSystemFontOfSize:76];
    y += 112;

    UILabel *cap = [self labelAtY:y height:20 size:13 color:[UIColor grayColor]];
    cap.text = @"电池实时充入功率";
    y += 26;

    // 充电器声明功率
    self.adapterLabel = [self labelAtY:y height:34 size:22 color:[UIColor colorWithRed:1.0 green:0.78 blue:0.32 alpha:1.0]];
    self.adapterLabel.text = @"充电器: --.- W";
    y += 44;

    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(24, y, w-48, 1)];
    line.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1.0];
    [self.view addSubview:line];
    y += 18;

    // 数据行
    self.volLabel = [self labelAtY:y height:26 size:16 color:[UIColor whiteColor]]; y += 30;
    self.curLabel = [self labelAtY:y height:26 size:16 color:[UIColor whiteColor]]; y += 30;
    self.tempLabel = [self labelAtY:y height:26 size:16 color:[UIColor whiteColor]]; y += 30;
    self.pctLabel = [self labelAtY:y height:26 size:16 color:[UIColor whiteColor]]; y += 30;
    self.healthLabel = [self labelAtY:y height:26 size:16 color:[UIColor whiteColor]]; y += 34;

    UIView *line2 = [[UIView alloc] initWithFrame:CGRectMake(24, y, w-48, 1)];
    line2.backgroundColor = [UIColor colorWithWhite:0.2 alpha:1.0];
    [self.view addSubview:line2];
    y += 16;

    // 充电器信息
    self.adapterInfoLabel = [self labelAtY:y height:56 size:13 color:[UIColor colorWithRed:0.6 green:0.8 blue:1.0 alpha:1.0]];
    self.adapterInfoLabel.numberOfLines = 3;
    self.adapterInfoLabel.text = @"充电器信息: --";
    y += 66;

    // 诊断区（可滚动）
    UILabel *dcap = [self labelAtY:y height:20 size:12 color:[UIColor grayColor]];
    dcap.text = @"诊断（每次刷新显示，方便排查）";
    y += 22;
    self.diagLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, y, w-48, 170)];
    self.diagLabel.font = [UIFont fontWithName:@"Menlo" size:10];
    self.diagLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    self.diagLabel.numberOfLines = 0;
    self.diagLabel.backgroundColor = [UIColor colorWithWhite:0.1 alpha:1.0];
    self.diagLabel.layer.cornerRadius = 6;
    self.diagLabel.clipsToBounds = YES;
    [self.view addSubview:self.diagLabel];

    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    scroll.contentSize = CGSizeMake(w, y + 180);
    for (UIView *v in [self.view.subviews copy]) {
        if (v == scroll) continue;
        [scroll addSubview:v];
    }
    [self.view addSubview:scroll];

    [self refresh];
    // 用 GCD dispatch_source 定时，彻底绕开 NSTimer（新版 SDK 模块关闭时类方法解析异常）
    dispatch_queue_t q = dispatch_get_main_queue();
    self.timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, q);
    if (self.timer) {
        dispatch_source_set_timer(self.timer,
                                  dispatch_time(DISPATCH_TIME_NOW, 1.0 * NSEC_PER_SEC),
                                  1.0 * NSEC_PER_SEC,
                                  0.1 * NSEC_PER_SEC);
        __weak typeof(self) weakSelf = self;
        dispatch_source_set_event_handler(self.timer, ^{
            __strong typeof(self) self = weakSelf;
            if (self) [self refresh];
        });
        dispatch_resume(self.timer);
    }
}

- (UILabel *)labelAtY:(CGFloat)y height:(CGFloat)h size:(CGFloat)size color:(UIColor *)color {
    CGFloat w = self.view.bounds.size.width;
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(24, y, w-48, h)];
    l.font = [UIFont systemFontOfSize:size];
    l.textColor = color;
    [self.view addSubview:l];
    return l;
}

- (NSString *)fmt:(double)v {
    return [NSString stringWithFormat:@"%.2f", v];
}

- (void)refresh {
    self.tick++;
    BatterySnapshot *s = [BatteryReader read];

    if (!s.ok) {
        self.stateLabel.text = @"✗ 未能读取电池数据（见下方诊断）";
        self.stateLabel.textColor = [UIColor colorWithRed:1.0 green:0.4 blue:0.4 alpha:1.0];
        self.powerLabel.text = @"--.- W";
        self.powerLabel.textColor = [UIColor darkGrayColor];
        self.diagLabel.text = s.diag;
        return;
    }

    // 状态与颜色
    if (s.externalConnected && s.chargePowerW > 0.05) {
        self.stateLabel.text = @"⚡ 正在充电";
        self.stateLabel.textColor = [UIColor colorWithRed:0.35 green:0.92 blue:0.55 alpha:1.0];
        self.powerLabel.textColor = [UIColor colorWithRed:0.35 green:0.92 blue:0.55 alpha:1.0];
    } else if (!s.externalConnected && s.chargePowerW < -0.05) {
        self.stateLabel.text = @"🔋 电池供电（放电中）";
        self.stateLabel.textColor = [UIColor colorWithRed:1.0 green:0.78 blue:0.32 alpha:1.0];
        self.powerLabel.textColor = [UIColor colorWithRed:1.0 green:0.78 blue:0.32 alpha:1.0];
    } else if (s.externalConnected) {
        self.stateLabel.text = @"已接电源（当前无电流）";
        self.stateLabel.textColor = [UIColor lightGrayColor];
        self.powerLabel.textColor = [UIColor lightGrayColor];
    } else {
        self.stateLabel.text = @"未接电源";
        self.stateLabel.textColor = [UIColor lightGrayColor];
        self.powerLabel.textColor = [UIColor lightGrayColor];
    }

    // 功率大字：放电时取绝对值显示
    double p = fabs(s.chargePowerW);
    if (p < 0.05) p = 0;
    self.powerLabel.text = [NSString stringWithFormat:@"%.2f W", p];

    if (s.adapterPowerW > 0) {
        self.adapterLabel.text = [NSString stringWithFormat:@"充电器声明: %.1f W", s.adapterPowerW];
    } else {
        self.adapterLabel.text = @"充电器声明: 读不到（见诊断）";
    }

    self.volLabel.text = [NSString stringWithFormat:@"电池电压    %.0f mV  (%.2f V)", s.voltageMv, s.voltageMv/1000.0];
    self.curLabel.text = [NSString stringWithFormat:@"瞬时电流    %.0f mA", s.currentMa];
    self.tempLabel.text = [NSString stringWithFormat:@"电池温度    %.1f ℃", s.temperatureRaw/10.0];
    self.pctLabel.text = [NSString stringWithFormat:@"当前电量    %d %%   循环 %d 次", s.percent, s.cycleCount];

    double health = (s.designCapacity > 0) ? (s.nominalCapacity / s.designCapacity * 100.0) : 0;
    if (health > 0) {
        self.healthLabel.text = [NSString stringWithFormat:@"电池健康    %.1f %%  (设计 %.0f / 实际 %.0f mAh)", health, s.designCapacity, s.nominalCapacity];
    } else {
        self.healthLabel.text = @"电池健康    --";
    }

    NSString *wireless = s.wireless ? @"无线充" : @"有线充";
    NSString *name = s.adapterName.length ? s.adapterName : (s.adapterDesc.length ? s.adapterDesc : @"未知");
    self.adapterInfoLabel.text = [NSString stringWithFormat:@"充电器: %@\n类型: %@   适配器电压 %.0f mV / 电流 %.0f mA\n名称: %@",
                                  name, wireless, s.adapterVoltageMv, s.adapterCurrentMa, s.adapterDesc ?: @"--"];

    // 诊断只显示前若干次（内容不变，避免每帧重设）
    if (self.tick <= 2) self.diagLabel.text = s.diag;
}

- (void)dealloc {
    if (self.timer) {
        dispatch_source_cancel(self.timer);
        self.timer = nil;
    }
}

@end
