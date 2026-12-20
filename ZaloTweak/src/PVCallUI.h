#import <UIKit/UIKit.h>

/// The red "Đang ghi âm" pill shown during a recorded call, and the
/// "Ghi âm cuộc gọi" screen (settings + recordings list).
@interface PVCallUI : NSObject
+ (instancetype)shared;
- (void)start;
+ (void)openList;
@end
