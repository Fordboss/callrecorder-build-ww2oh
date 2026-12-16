#import <Foundation/Foundation.h>

@interface BatterySnapshot : NSObject

// 功率
@property(nonatomic) double chargePowerW;      // 电池实际充入功率 W（电压×瞬时电流），放电为负
@property(nonatomic) double adapterPowerW;     // 充电器声明功率 W
// 电池
@property(nonatomic) double voltageMv;         // 电池电压 mV
@property(nonatomic) double currentMa;         // 瞬时电流 mA（正=充电，负=放电）
@property(nonatomic) double temperatureRaw;    // 温度原始值
@property(nonatomic) int percent;              // 电量百分比
@property(nonatomic) int cycleCount;           // 循环次数
@property(nonatomic) double designCapacity;    // 设计容量 mAh
@property(nonatomic) double nominalCapacity;   // 实际容量 mAh
@property(nonatomic) double rawCapacity;       // 原始电量 mAh
// 充电器
@property(nonatomic) double adapterVoltageMv;
@property(nonatomic) double adapterCurrentMa;
@property(nonatomic, copy) NSString *adapterName;
@property(nonatomic, copy) NSString *adapterDesc;
@property(nonatomic) BOOL wireless;
@property(nonatomic) BOOL externalConnected;
@property(nonatomic) BOOL isCharging;
// 状态
@property(nonatomic) BOOL ok;                  // 是否读到电池服务
@property(nonatomic, copy) NSString *diag;     // 诊断文本（每个键的读取结果）

@end

@interface BatteryReader : NSObject
+ (BatterySnapshot *)read;
@end
