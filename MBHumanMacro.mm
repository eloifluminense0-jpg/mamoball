#import "MBHumanMacro.h"
#include <math.h>
#include <stdlib.h>

static double MBUniform(double minVal, double maxVal) {
    if (maxVal <= minVal) {
        return minVal;
    }
    double r = (double)arc4random_uniform(UINT32_MAX) / (double)UINT32_MAX;
    return minVal + (maxVal - minVal) * r;
}

static double MBGauss(double mean, double stdDev, double minVal, double maxVal) {
    double u1 = ((double)arc4random_uniform(UINT32_MAX) + 1.0) / ((double)UINT32_MAX + 1.0);
    double u2 = (double)arc4random_uniform(UINT32_MAX) / (double)UINT32_MAX;
    double z0 = sqrt(-2.0 * log(u1)) * cos(2.0 * M_PI * u2);
    double val = mean + z0 * stdDev;
    if (val < minVal) val = minVal;
    if (val > maxVal) val = maxVal;
    return val;
}

@interface MBHumanMacro ()
@property (nonatomic, assign) NSInteger streakCount;
@property (nonatomic, assign) NSTimeInterval lastFireTime;
@end

@implementation MBHumanMacro

+ (instancetype)shared {
    static MBHumanMacro *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[MBHumanMacro alloc] init];
        instance.preset = MBProfilePresetHuman;
    });
    return instance;
}

- (void)firePass:(CGPoint)passPoint shoot:(CGPoint)shootPoint inView:(UIView * _Nullable)view {
    NSTimeInterval now = [[NSProcessInfo processInfo] systemUptime];
    if (self.lastFireTime > 0.0 && (now - self.lastFireTime) < 1.2) {
        self.streakCount += 1;
    } else {
        self.streakCount = 0;
    }
    self.lastFireTime = now;

    double fatigueFactor = 1.0 + MIN(0.35, self.streakCount * 0.04);

    double skipChance = (self.preset == MBProfilePresetSlightlyStrong) ? 0.02 : 0.05;
    double doubleShootChance = (self.preset == MBProfilePresetSlightlyStrong) ? 0.14 : 0.08;

    if (MBUniform(0.0, 1.0) < skipChance) {
        return;
    }

    double preMs = MBGauss(14.0 * fatigueFactor, 5.0, 6.0, 35.0);
    double passHoldMs = (self.preset == MBProfilePresetSlightlyStrong)
        ? MBGauss(24.0, 5.0, 15.0, 38.0)
        : MBGauss(21.0, 6.0, 14.0, 36.0);
    double gapMs = MBGauss(44.0 * fatigueFactor, 11.0, 24.0, 85.0);
    double shootHoldMs = (self.preset == MBProfilePresetSlightlyStrong)
        ? MBGauss(78.0, 12.0, 52.0, 110.0)
        : MBGauss(68.0, 14.0, 42.0, 105.0);

    MBTapHandler handler = self.tapHandler;
    if (!handler) {
        return;
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(preMs * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
        handler(passPoint, view, passHoldMs);

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(gapMs * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
            handler(shootPoint, view, shootHoldMs);

            if (MBUniform(0.0, 1.0) < doubleShootChance) {
                double extraGapMs = MBGauss(55.0 * fatigueFactor, 12.0, 32.0, 95.0);
                double extraHoldMs = MBGauss(52.0, 10.0, 32.0, 80.0);
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(extraGapMs * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                    handler(shootPoint, view, extraHoldMs);
                });
            }
        });
    });
}

@end
