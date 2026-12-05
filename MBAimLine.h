#import <UIKit/UIKit.h>

@interface MBAimLine : NSObject
+ (instancetype)shared;
- (void)start;
- (void)stop;
- (void)hide;
- (void)updateWithTouchX:(float)touchX touchY:(float)touchY;
- (void)dumpCandidates;
@end
