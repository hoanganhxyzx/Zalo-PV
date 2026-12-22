// SPDX-License-Identifier: GPL-3.0-or-later
#import <Foundation/Foundation.h>

/// What Zalo's own screen shows during a call, written to a movie without sound. The sound
/// comes from PVRecorder, which joins the two. iOS asks the user before it hands over the
/// screen, and gives it only while Zalo is in front: leaving Zalo ends one part and coming
/// back starts the next.
@interface PVCallVideoPart : NSObject
@property (nonatomic, strong) NSURL *url;
@property (nonatomic) double start;    // seconds of the host clock, the one mach_absolute_time counts
@end

@interface PVCallVideo : NSObject      // main thread
- (instancetype)initWithFolder:(NSURL *)folder;
/// `answer`: whether iOS gave the screen. Called on main.
- (void)start:(void (^)(BOOL on))answer;
- (void)stop;
@property (nonatomic, readonly) BOOL on;
/// The finished parts. Waits until the last one is closed; not on main.
- (NSArray<PVCallVideoPart *> *)finishedParts;
/// The parts and the call's sound in one mp4, neither encoded again. `base`: host-clock
/// second at which the sound begins; without sound the first picture is the beginning.
+ (BOOL)join:(NSArray<PVCallVideoPart *> *)parts sound:(NSURL *)sound base:(double)base to:(NSURL *)file seconds:(double *)seconds;
@end
