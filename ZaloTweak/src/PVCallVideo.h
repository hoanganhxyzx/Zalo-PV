// SPDX-License-Identifier: GPL-3.0-or-later
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>

/// The picture of a call, written to a movie without sound. The sound comes from PVRecorder,
/// which joins the two. With Zalo in front it is what Zalo's screen shows; iOS asks the user
/// before it hands that over, and gives it to no app that has been left. So with the call made
/// small over other apps it is the other side's picture, taken where Zalo draws it.
@interface PVCallVideoPart : NSObject
@property (nonatomic, strong) NSURL *url;
@property (nonatomic) double start;    // seconds of the host clock, the one mach_absolute_time counts
@end

@interface PVCallVideo : NSObject      // main thread
- (instancetype)initWithFolder:(NSURL *)folder;
/// `answer`: whether iOS gave the screen. Called on main.
- (void)start:(void (^)(BOOL on))answer;
- (void)stop;
@property (nonatomic, readonly) BOOL on;   // the picture is being kept, either way
/// The finished parts. Waits until the last one is closed; not on main.
- (NSArray<PVCallVideoPart *> *)finishedParts;
/// The parts and the call's sound in one mp4, neither encoded again. `base`: host-clock
/// second at which the sound begins; without sound the first picture is the beginning.
+ (BOOL)join:(NSArray<PVCallVideoPart *> *)parts sound:(NSURL *)sound base:(double)base to:(NSURL *)file seconds:(double *)seconds;
@end

/// Called where Zalo draws a call: cheap unless a call made small is being kept.
FOUNDATION_EXPORT BOOL PVCallPictureWanted(void);
FOUNDATION_EXPORT void PVCallPicture(const void *drawer, CVPixelBufferRef picture);
/// Three planes as the call's decoder leaves them, put together for the movie.
FOUNDATION_EXPORT CVPixelBufferRef PVCallPictureFromPlanes(const uint8_t *const planes[3], const size_t strides[3], size_t width, size_t height) CF_RETURNS_RETAINED;
