#import "BatteryReader.h"
#import <IOKit/IOKitLib.h>

/*
 读 IOKit 的 AppleSmartBattery 服务属性 —— ChargeLimiter / 爱思 同款数据源。
 ★ 全部用 dlopen + 字符串路径不现实（IOKit 是公开框架，直接 import 即可），
   但每个属性键都用字符串读取，缺键就跳过并记进 diag，绝不因为某个键缺失而崩溃。
 ★ iOS 上 IOKit 框架一定存在，link 它不会导致启动崩；真正要的是 entitlements 里的
   com.apple.private.iokit，巨魔 CoreTrust 会坐实，普通自签读到的全是空。
 */

static NSNumber *NumFromDict(CFDictionaryRef d, CFStringRef key) {
    if (!d) return nil;
    CFTypeRef v = CFDictionaryGetValue(d, key);
    if (!v) return nil;
    if (CFGetTypeID(v) == CFNumberGetTypeID()) {
        double x = 0;
        CFNumberGetValue((CFNumberRef)v, kCFNumberDoubleType, &x);
        return @(x);
    }
    if (CFGetTypeID(v) == CFBooleanGetTypeID()) {
        return @(CFBooleanGetValue((CFBooleanRef)v) ? 1 : 0);
    }
    return nil;
}

static NSString *StrFromDict(CFDictionaryRef d, CFStringRef key) {
    if (!d) return nil;
    CFTypeRef v = CFDictionaryGetValue(d, key);
    if (!v) return nil;
    if (CFGetTypeID(v) == CFStringGetTypeID()) return (__bridge NSString *)v;
    return nil;
}

@implementation BatterySnapshot
@end

@implementation BatteryReader : NSObject

+ (BatterySnapshot *)read {
    BatterySnapshot *s = [BatterySnapshot new];
    NSMutableString *diag = [NSMutableString string];
    s.ok = NO;
    s.diag = @"";
    [diag appendString:@"=== 充电功率检测 诊断 ===\n"];

    // 1) 找 AppleSmartBattery 服务
    // iOS 上 kIOMasterPortDefault 标记为 unavailable，用 0（MACH_PORT_NULL，等价）代替
    mach_port_t masterPort = 0;
    io_service_t battery = IOServiceGetMatchingService(
        masterPort,
        IOServiceMatching("AppleSmartBattery"));
    // 部分机型服务名不同，兜底
    if (!battery) {
        battery = IOServiceGetMatchingService(
            masterPort,
            IOServiceMatching("IOAppleSmartBattery"));
        [diag appendString:@"主键 AppleSmartBattery 未命中，尝试 IOAppleSmartBattery\n"];
    }
    if (!battery) {
        [diag appendString:@"✗ 找不到电池服务：entitlements 未生效或机型不支持\n"];
        s.diag = diag;
        return s;
    }
    s.ok = YES;
    [diag appendString:@"✓ 电池服务已命中\n"];

    CFMutableDictionaryRef props = NULL;
    kern_return_t kr = IORegistryEntryCreateCFProperties(battery, &props, kCFAllocatorDefault, 0);
    IOObjectRelease(battery);
    if (kr != KERN_SUCCESS || !props) {
        [diag appendFormat:@"✗ 读取属性失败 kr=%d\n", kr];
        s.diag = diag;
        return s;
    }
    [diag appendFormat:@"✓ 属性字典读到位，共 %lu 个键\n", (unsigned long)CFDictionaryGetCount(props)];

    // 2) 电池基础量
    NSNumber *n;
    n = NumFromDict(props, CFSTR("Voltage"));        if (n) { s.voltageMv = n.doubleValue; [diag appendFormat:@"Voltage=%.0f mV\n", s.voltageMv]; }
    n = NumFromDict(props, CFSTR("InstantAmperage"));
    if (n) {
        double ma = n.doubleValue;
        // iOS 用无符号表示负数：>100000 时按 2^32 补码还原
        if (ma > 100000) ma -= 4294967296.0;
        s.currentMa = ma;
        [diag appendFormat:@"InstantAmperage=%.0f mA\n", ma];
    }
    n = NumFromDict(props, CFSTR("Temperature"));     if (n) { s.temperatureRaw = n.doubleValue; [diag appendFormat:@"Temperature=%.0f (×10=%.1f℃)\n", s.temperatureRaw, s.temperatureRaw/10.0]; }
    n = NumFromDict(props, CFSTR("CurrentCapacity")); if (n) { s.percent = n.intValue; [diag appendFormat:@"CurrentCapacity=%d %%\n", s.percent]; }
    n = NumFromDict(props, CFSTR("CycleCount"));      if (n) { s.cycleCount = n.intValue; [diag appendFormat:@"CycleCount=%d\n", s.cycleCount]; }
    n = NumFromDict(props, CFSTR("DesignCapacity"));  if (n) { s.designCapacity = n.doubleValue; [diag appendFormat:@"DesignCapacity=%.0f mAh\n", s.designCapacity]; }
    n = NumFromDict(props, CFSTR("NominalChargeCapacity")); if (n) { s.nominalCapacity = n.doubleValue; [diag appendFormat:@"NominalChargeCapacity=%.0f mAh\n", s.nominalCapacity]; }
    n = NumFromDict(props, CFSTR("AppleRawCurrentCapacity")); if (n) { s.rawCapacity = n.doubleValue; [diag appendFormat:@"AppleRawCurrentCapacity=%.0f mAh\n", s.rawCapacity]; }
    n = NumFromDict(props, CFSTR("ExternalConnected")); if (n) { s.externalConnected = n.boolValue; }
    n = NumFromDict(props, CFSTR("IsCharging"));        if (n) { s.isCharging = n.boolValue; }
    [diag appendFormat:@"ExternalConnected=%@ IsCharging=%@\n", s.externalConnected?@"是":@"否", s.isCharging?@"是":@"否"];

    // 3) 充电器信息 AdapterDetails
    CFTypeRef adRaw = CFDictionaryGetValue(props, CFSTR("AdapterDetails"));
    if (adRaw && CFGetTypeID(adRaw) == CFDictionaryGetTypeID()) {
        CFDictionaryRef ad = (CFDictionaryRef)adRaw;
        [diag appendString:@"— AdapterDetails —\n"];
        n = NumFromDict(ad, CFSTR("Watts"));          if (n) { s.adapterPowerW = n.doubleValue; [diag appendFormat:@"Watts=%.0f W\n", s.adapterPowerW]; }
        n = NumFromDict(ad, CFSTR("Voltage"));        if (n) { s.adapterVoltageMv = n.doubleValue; [diag appendFormat:@"适配器Voltage=%.0f mV\n", s.adapterVoltageMv]; }
        n = NumFromDict(ad, CFSTR("Current"));        if (n) { s.adapterCurrentMa = n.doubleValue; [diag appendFormat:@"适配器Current=%.0f mA\n", s.adapterCurrentMa]; }
        NSString *nm = StrFromDict(ad, CFSTR("Name"));      if (nm) { s.adapterName = nm; [diag appendFormat:@"Name=%@\n", nm]; }
        NSString *ds = StrFromDict(ad, CFSTR("Description")); if (ds) { s.adapterDesc = ds; [diag appendFormat:@"Description=%@\n", ds]; }
        n = NumFromDict(ad, CFSTR("IsWireless"));      if (n) { s.wireless = n.boolValue; [diag appendFormat:@"IsWireless=%@\n", s.wireless?@"是":@"否"]; }
        // 若没有直接的 Watts，用电压×电流算
        if (s.adapterPowerW <= 0 && s.adapterVoltageMv > 0 && s.adapterCurrentMa > 0) {
            s.adapterPowerW = s.adapterVoltageMv * s.adapterCurrentMa / 1000000.0;
            [diag appendFormat:@"Watts 缺失，改用 V×I 算出 %.1f W\n", s.adapterPowerW];
        }
    } else {
        [diag appendString:@"— AdapterDetails 缺失（可能未插电或该机型的充电器信息在别处）—\n"];
    }

    // 4) 算电池实际充入功率 P = V(mV) × I(mA) / 1e6
    s.chargePowerW = s.voltageMv * s.currentMa / 1000000.0;
    [diag appendFormat:@"→ 电池功率 = %.0f mV × %.0f mA / 1e6 = %.2f W\n", s.voltageMv, s.currentMa, s.chargePowerW];

    CFRelease(props);
    s.diag = diag;
    return s;
}

@end
