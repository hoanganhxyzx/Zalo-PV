// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVCallVideo.h"
#import "PVLog.h"
#import <AVFoundation/AVFoundation.h>
#import <ReplayKit/ReplayKit.h>
#import <UIKit/UIKit.h>
#include <stdatomic.h>

@implementation PVCallVideoPart
@end

static _Atomic(bool) gSmall;                     // a call made small is being kept
static _Atomic(int) gWaiting;                    // pictures on their way to the writer
static __weak PVCallVideo *gKeeper;              // main, and read under gSmall

@interface PVCallVideo ()
- (void)drawn:(CVPixelBufferRef)picture by:(const void *)drawer at:(CMTime)at;
@end

@implementation PVCallVideo {
    NSURL *_folder;
    dispatch_queue_t _q;                         // the writer and everything below it
    AVAssetWriter *_writer;
    AVAssetWriterInput *_input;
    PVCallVideoPart *_part;
    CMTime _last;
    NSUInteger _frames;
    BOOL _open;
    NSMutableArray<PVCallVideoPart *> *_parts;
    dispatch_group_t _closing;
    BOOL _wanted, _asking, _screen, _small;      // main: the screen is ours, the call's picture is
    int _w, _h;                                  // one size for every part, as one track needs
    BOOL _fromScreen;                            // on _q: which of the two may write now
    int _failed;
    const void *_drawer;                         // on _q: whose picture is kept, and since when
    CFTimeInterval _seen;
}
- (instancetype)initWithFolder:(NSURL *)folder {
    if (!(self = [super init])) return nil;
    _folder = folder;
    _q = dispatch_queue_create("pv.call.video", DISPATCH_QUEUE_SERIAL);
    _parts = [NSMutableArray array];
    _closing = dispatch_group_create();
    CGSize full = UIScreen.mainScreen.nativeBounds.size;   // upright, whichever way the phone is held
    _w = 720;                                    // the call's own picture is no sharper than this
    _h = full.width > 0 ? (int)(720 * full.height / full.width / 2) * 2 : 1560;
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(left) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [nc addObserver:self selector:@selector(back) name:UIApplicationDidBecomeActiveNotification object:nil];
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }

- (BOOL)on { return _screen || _small; }
- (void)start:(void (^)(BOOL))answer {
    if (_screen || _asking) return;
    RPScreenRecorder *screen = RPScreenRecorder.sharedRecorder;
    if (!screen.available || screen.recording) {
        PVLog(@"film: not available busy=%d", screen.recording);
        if (answer) answer(NO);
        return;
    }
    _wanted = _asking = YES;
    screen.microphoneEnabled = NO;               // the call has the microphone
    screen.cameraEnabled = NO;
    __weak typeof(self) weak = self;
    dispatch_async(_q, ^{ self->_open = self->_fromScreen = YES; self->_failed = 0; });
    [screen startCaptureWithHandler:^(CMSampleBufferRef sample, RPSampleBufferType type, NSError *error) {
        if (error || type != RPSampleBufferTypeVideo) return;
        typeof(self) me = weak;
        if (me) dispatch_sync(me->_q, ^{ if (me->_fromScreen) [me take:sample]; });
    } completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) me = weak;
            if (!me) { if (!error) [RPScreenRecorder.sharedRecorder stopCaptureWithHandler:^(NSError *e) {}]; return; }
            me->_asking = NO;
            me->_screen = !error;
            PVLog(@"film: asked code=%ld", (long)error.code);
            if (error) me->_wanted = NO;
            else if (!me->_wanted || UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) {
                me->_screen = NO; [me giveBack];     // the call was over, or Zalo left, before the answer
            }
            if (answer) answer(me->_screen);
        });
    }];
}
- (void)stop {
    _wanted = NO;
    [self pause];
}
- (void)pause {
    if (!self.on) return;
    if (_screen) [self giveBack];
    atomic_store(&gSmall, false);
    [self close];
    _screen = _small = NO;
}
- (void)giveBack { [RPScreenRecorder.sharedRecorder stopCaptureWithHandler:^(NSError *error) {}]; }
- (void)left {
    if (!_wanted) return;
    [self pause];
    dispatch_async(_q, ^{ self->_open = YES; self->_fromScreen = NO; self->_failed = 0; self->_drawer = NULL; });   // after the screen's part is closed
    _small = YES;
    gKeeper = self;
    atomic_store(&gSmall, true);
}
- (void)back {
    if (!_wanted || _screen) return;
    [self pause];
    [self start:nil];
}
// From Zalo's drawing thread. The writer works on its own queue: the call never waits for it.
- (void)drawn:(CVPixelBufferRef)picture by:(const void *)drawer at:(CMTime)at {
    CVPixelBufferRetain(picture);
    dispatch_async(_q, ^{
        // A group call draws several people. One is kept, until that one has been gone a while.
        CFTimeInterval now = CACurrentMediaTime();
        if (!self->_fromScreen && (!self->_drawer || self->_drawer == drawer || now - self->_seen > 1.5)) {
            self->_drawer = drawer; self->_seen = now;
            CMVideoFormatDescriptionRef kind = NULL;
            CMSampleBufferRef sample = NULL;
            CMSampleTimingInfo when = { kCMTimeInvalid, at, kCMTimeInvalid };
            if (!CMVideoFormatDescriptionCreateForImageBuffer(kCFAllocatorDefault, picture, &kind) &&
                !CMSampleBufferCreateReadyWithImageBuffer(kCFAllocatorDefault, picture, kind, &when, &sample)) [self take:sample];
            if (sample) CFRelease(sample);
            if (kind) CFRelease(kind);
        }
        CVPixelBufferRelease(picture);
        atomic_fetch_sub(&gWaiting, 1);
    });
}

// On _q.
- (void)take:(CMSampleBufferRef)sample {
    if (!_open || !CMSampleBufferDataIsReady(sample)) return;
    CVImageBufferRef image = CMSampleBufferGetImageBuffer(sample);
    CMTime at = CMSampleBufferGetPresentationTimeStamp(sample);
    if (!image || !CMTIME_IS_NUMERIC(at)) return;
    if (!_writer) {
        NSDictionary *how = @{ AVVideoCodecKey : AVVideoCodecTypeH264, AVVideoWidthKey : @(_w), AVVideoHeightKey : @(_h),
            AVVideoScalingModeKey : AVVideoScalingModeResizeAspect,
            AVVideoCompressionPropertiesKey : @{ AVVideoAverageBitRateKey : @2000000, AVVideoMaxKeyFrameIntervalKey : @60, AVVideoExpectedSourceFrameRateKey : @30 } };
        PVCallVideoPart *part = [PVCallVideoPart new];
        part.url = [_folder URLByAppendingPathComponent:[NSString stringWithFormat:@"film-%@.mov", NSUUID.UUID.UUIDString]];
        NSError *error = nil;
        AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:part.url fileType:AVFileTypeQuickTimeMovie error:&error];
        if (![writer canApplyOutputSettings:how forMediaType:AVMediaTypeVideo]) writer = nil;
        AVAssetWriterInput *input = writer ? [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:how] : nil;
        input.expectsMediaDataInRealTime = YES;
        writer.movieFragmentInterval = CMTimeMake(2, 1);   // readable up to here if iOS or Zalo ends it
        if (input && [writer canAddInput:input]) [writer addInput:input]; else writer = nil;
        if (![writer startWriting]) { _open = NO; PVLog(@"film: cannot write code=%ld", (long)(error ?: writer.error).code); return; }
        [writer startSessionAtSourceTime:at];
        double now = CMTimeGetSeconds(CMClockGetTime(CMClockGetHostTimeClock())), first = CMTimeGetSeconds(at);
        part.start = fabs(now - first) < 5 ? first : now;
        _writer = writer; _input = input; _part = part; _last = kCMTimeInvalid; _frames = 0;
    }
    if (CMTIME_IS_VALID(_last) && CMTimeGetSeconds(CMTimeSubtract(at, _last)) < 1.0 / 31) return;
    if (_writer.status == AVAssetWriterStatusFailed) {   // iOS stops an encoder when an app is left: begin again
        PVLog(@"film: stopped frames=%lu code=%ld", (unsigned long)_frames, (long)_writer.error.code);
        if (_frames) [_parts addObject:_part];
        _writer = nil; _input = nil; _part = nil;
        if (++_failed > 5) _open = NO;
        return;
    }
    if (_writer.status != AVAssetWriterStatusWriting || !_input.readyForMoreMediaData) return;
    if ([_input appendSampleBuffer:sample]) { _last = at; _frames++; }
}
- (void)close {
    dispatch_group_enter(_closing);
    BOOL small = _small;
    dispatch_async(_q, ^{
        self->_open = NO;
        AVAssetWriter *writer = self->_writer;
        PVCallVideoPart *part = self->_part;
        NSUInteger frames = self->_frames;
        AVAssetWriterInput *input = self->_input;
        self->_writer = nil; self->_input = nil; self->_part = nil;
        if (!writer) { dispatch_group_leave(self->_closing); return; }
        // Added before it is finished: if iOS cuts the last seconds off, the rest still opens.
        if (frames) [self->_parts addObject:part];
        if (writer.status != AVAssetWriterStatusWriting) {
            PVLog(@"film: part frames=%lu small=%d code=%ld", (unsigned long)frames, small, (long)writer.error.code);
            dispatch_group_leave(self->_closing);
            return;
        }
        [input markAsFinished];
        [writer finishWritingWithCompletionHandler:^{
            PVLog(@"film: part frames=%lu small=%d code=%ld", (unsigned long)frames, small, (long)writer.error.code);
            dispatch_group_leave(self->_closing);
        }];
    });
}
- (NSArray<PVCallVideoPart *> *)finishedParts {
    dispatch_group_wait(_closing, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC));
    __block NSArray *all;
    dispatch_sync(_q, ^{ all = [self->_parts copy]; });
    return all;
}

+ (BOOL)join:(NSArray<PVCallVideoPart *> *)parts sound:(NSURL *)sound base:(double)base to:(NSURL *)file seconds:(double *)seconds {
    if (!parts.count) return NO;
    NSDictionary *exact = @{ AVURLAssetPreferPreciseDurationAndTimingKey : @YES };
    AVMutableComposition *film = [AVMutableComposition composition];
    AVMutableCompositionTrack *pictures = nil;
    CMTime end = kCMTimeZero;
    if (!sound) base = parts.firstObject.start;
    for (PVCallVideoPart *part in parts) {
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:part.url options:exact];
        AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
        if (!track) continue;
        CMTimeRange range = track.timeRange;
        CMTime at = CMTimeMakeWithSeconds(part.start - base, 600);
        if (CMTimeCompare(at, end) < 0) {        // begins before the sound, or before the last part ended
            CMTime cut = CMTimeSubtract(end, at);
            if (CMTimeCompare(cut, range.duration) >= 0) continue;
            range = CMTimeRangeMake(CMTimeAdd(range.start, cut), CMTimeSubtract(range.duration, cut));
            at = end;
        }
        if (!pictures) {
            pictures = [film addMutableTrackWithMediaType:AVMediaTypeVideo preferredTrackID:kCMPersistentTrackID_Invalid];
            pictures.preferredTransform = track.preferredTransform;
        }
        NSError *error = nil;
        if ([pictures insertTimeRange:range ofTrack:track atTime:at error:&error]) end = CMTimeAdd(at, range.duration);
        else PVLog(@"film: part refused code=%ld", (long)error.code);
    }
    if (!pictures || CMTimeGetSeconds(end) < 1) return NO;
    if (sound) {
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:sound options:exact];
        AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeAudio].firstObject;
        if (!track || ![[film addMutableTrackWithMediaType:AVMediaTypeAudio preferredTrackID:kCMPersistentTrackID_Invalid]
                insertTimeRange:track.timeRange ofTrack:track atTime:kCMTimeZero error:nil]) return NO;
    }
    AVAssetExportSession *out = [[AVAssetExportSession alloc] initWithAsset:film presetName:AVAssetExportPresetPassthrough];
    out.outputURL = file;
    out.outputFileType = AVFileTypeMPEG4;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [out exportAsynchronouslyWithCompletionHandler:^{ dispatch_semaphore_signal(done); }];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    PVLog(@"film: joined parts=%lu sound=%d code=%ld", (unsigned long)parts.count, sound != nil, (long)out.error.code);
    if (seconds) *seconds = CMTimeGetSeconds(film.duration);
    return out.status == AVAssetExportSessionStatusCompleted;
}
@end

BOOL PVCallPictureWanted(void) { return atomic_load_explicit(&gSmall, memory_order_relaxed); }
void PVCallPicture(const void *drawer, CVPixelBufferRef picture) {
    if (!picture || !PVCallPictureWanted()) return;
    PVCallVideo *keeper = gKeeper;
    if (!keeper) return;
    if (atomic_fetch_add(&gWaiting, 1) >= 3) { atomic_fetch_sub(&gWaiting, 1); return; }   // behind: leave this one out
    [keeper drawn:picture by:drawer at:CMClockGetTime(CMClockGetHostTimeClock())];
}
CVPixelBufferRef PVCallPictureFromPlanes(const uint8_t *const planes[3], const size_t strides[3], size_t width, size_t height) {
    CVPixelBufferRef out = NULL;
    NSDictionary *kind = @{ (id)kCVPixelBufferIOSurfacePropertiesKey : @{} };
    if (!width || !height || strides[0] < width || CVPixelBufferCreate(kCFAllocatorDefault, width, height,
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, (__bridge CFDictionaryRef)kind, &out)) return NULL;
    size_t half = (width + 1) / 2, rows = (height + 1) / 2;
    if (strides[1] < half || strides[2] < half || CVPixelBufferLockBaseAddress(out, 0)) { CVPixelBufferRelease(out); return NULL; }
    uint8_t *y = CVPixelBufferGetBaseAddressOfPlane(out, 0), *uv = CVPixelBufferGetBaseAddressOfPlane(out, 1);
    size_t ys = CVPixelBufferGetBytesPerRowOfPlane(out, 0), uvs = CVPixelBufferGetBytesPerRowOfPlane(out, 1);
    size_t uvw = MIN(half, CVPixelBufferGetWidthOfPlane(out, 1)), uvh = MIN(rows, CVPixelBufferGetHeightOfPlane(out, 1));
    for (size_t i = 0; i < height; i++) memcpy(y + i * ys, planes[0] + i * strides[0], width);
    for (size_t i = 0; i < uvh; i++) {
        const uint8_t *u = planes[1] + i * strides[1], *v = planes[2] + i * strides[2];
        uint8_t *to = uv + i * uvs;
        for (size_t j = 0; j < uvw; j++) { to[2 * j] = u[j]; to[2 * j + 1] = v[j]; }
    }
    CVPixelBufferUnlockBaseAddress(out, 0);
    return out;
}
