// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>

// Takes a snapshot, so playback events cannot change which item a tap selects.
@interface PVPreview : UIViewController
- (instancetype)initWithMovies:(NSArray<NSURL *> *)urls
                       onSelect:(void (^)(NSURL *))select
                       onBrowse:(void (^)(void))browse;
@end
