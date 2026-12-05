#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, MBProfilePreset) {
    MBProfilePresetHuman = 0,
    MBProfilePresetSlightlyStrong = 1
};

typedef void (^MBTapHandler)(CGPoint point, UIView * _Nullable view, double holdMs);

@interface MBHumanMacro : NSObject

@property (nonatomic, assign) MBProfilePreset preset;
@property (nonatomic, copy, nullable) MBTapHandler tapHandler;

+ (instancetype)shared;
- (void)firePass:(CGPoint)passPoint shoot:(CGPoint)shootPoint inView:(UIView * _Nullable)view;

@end

NS_ASSUME_NONNULL_END
