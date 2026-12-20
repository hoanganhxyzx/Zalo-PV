// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>

@interface PVListen : UIViewController
- (instancetype)initWithFile:(NSURL *)file name:(NSString *)name date:(NSDate *)date canPlay:(BOOL (^)(void))allowed;
@end
