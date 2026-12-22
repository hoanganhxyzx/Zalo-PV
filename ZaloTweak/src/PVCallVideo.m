// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVCallVideo.h"
#import "PVLog.h"
#import <AVFoundation/AVFoundation.h>
#import <ReplayKit/ReplayKit.h>
#import <UIKit/UIKit.h>

@implementation PVCallVideoPart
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
    BOOL _wanted, _asking;                       // main
}
- (instancetype)initWithFolder:(NSURL *)folder {
    if (!(self = [super init])) return nil;
    _folder = folder;
    _q = dispatch_queue_create("pv.call.video", DISPATCH_QUEUE_SERIAL);
    _parts = [NSMutableArray array];
    _closing = dispatch_group_create();
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(left) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [nc addObserver:self selector:@selector(back) name:UIApplicationDidBecomeActiveNotification object:nil];
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }

- (void)start:(void (^)(BOOL))answer {
    if (_on || _asking) return;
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
    dispatch_async(_q, ^{ self->_open = YES; });
    [screen startCaptureWithHandler:^(CMSampleBufferRef sample, RPSampleBufferType type, NSError *error) {
        if (error || type != RPSampleBufferTypeVideo) return;
        typeof(self) me = weak;
        if (me) dispatch_sync(me->_q, ^{ [me take:sample]; });
    } completionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) me = weak;
            if (!me) { if (!error) [RPScreenRecorder.sharedRecorder stopCaptureWithHandler:^(NSError *e) {}]; return; }
            me->_asking = NO;
            me->_on = !error;
            PVLog(@"film: asked code=%ld", (long)error.code);
            if (error) me->_wanted = NO;
            else if (!me->_wanted || UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) {
                me->_on = NO; [me giveBack];     // the call was over, or Zalo left, before the answer
            }
            if (answer) answer(me->_on);
        });
    }];
}
- (void)stop {
    _wanted = NO;
    [self pause];
}
- (void)pause {
    if (!_on) return;
    _on = NO;
    [self giveBack];
    [self close];
}
- (void)giveBack { [RPScreenRecorder.sharedRecorder stopCaptureWithHandler:^(NSError *error) {}]; }
- (void)left { [self pause]; }
- (void)back { if (_wanted && !_on) [self start:nil]; }

// On _q.
- (void)take:(CMSampleBufferRef)sample {
    if (!_open || !CMSampleBufferDataIsReady(sample)) return;
    CVImageBufferRef image = CMSampleBufferGetImageBuffer(sample);
    CMTime at = CMSampleBufferGetPresentationTimeStamp(sample);
    if (!image || !CMTIME_IS_NUMERIC(at)) return;
    if (!_writer) {
        size_t w = CVPixelBufferGetWidth(image), h = CVPixelBufferGetHeight(image);
        if (!w || !h) return;
        double k = MIN(1, 720.0 / MIN(w, h));    // the call's own picture is no sharper than this
        NSDictionary *how = @{ AVVideoCodecKey : AVVideoCodecTypeH264,
            AVVideoWidthKey : @((int)(w * k / 2) * 2), AVVideoHeightKey : @((int)(h * k / 2) * 2),
            AVVideoScalingModeKey : AVVideoScalingModeResizeAspect,
            AVVideoCompressionPropertiesKey : @{ AVVideoAverageBitRateKey : @2000000, AVVideoMaxKeyFrameIntervalKey : @60, AVVideoExpectedSourceFrameRateKey : @30 } };
        PVCallVideoPart *part = [PVCallVideoPart new];
        part.url = [_folder URLByAppendingPathComponent:[NSString stringWithFormat:@"film-%lu.mov", (unsigned long)_parts.count]];
        NSError *error = nil;
        AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:part.url fileType:AVFileTypeQuickTimeMovie error:&error];
        if (![writer canApplyOutputSettings:how forMediaType:AVMediaTypeVideo]) writer = nil;
        AVAssetWriterInput *input = writer ? [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:how] : nil;
        input.expectsMediaDataInRealTime = YES;
        writer.movieFragmentInterval = CMTimeMake(5, 1);   // readable up to here if Zalo is closed
        if (input && [writer canAddInput:input]) [writer addInput:input]; else writer = nil;
        if (![writer startWriting]) { _open = NO; PVLog(@"film: cannot write code=%ld", (long)(error ?: writer.error).code); return; }
        [writer startSessionAtSourceTime:at];
        double now = CMTimeGetSeconds(CMClockGetTime(CMClockGetHostTimeClock())), first = CMTimeGetSeconds(at);
        part.start = fabs(now - first) < 5 ? first : now;
        _writer = writer; _input = input; _part = part; _last = kCMTimeInvalid; _frames = 0;
    }
    if (CMTIME_IS_VALID(_last) && CMTimeGetSeconds(CMTimeSubtract(at, _last)) < 1.0 / 31) return;
    if (_writer.status != AVAssetWriterStatusWriting || !_input.readyForMoreMediaData) return;
    if ([_input appendSampleBuffer:sample]) { _last = at; _frames++; }
}
- (void)close {
    dispatch_group_enter(_closing);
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
            PVLog(@"film: part frames=%lu code=%ld", (unsigned long)frames, (long)writer.error.code);
            dispatch_group_leave(self->_closing);
            return;
        }
        [input markAsFinished];
        [writer finishWritingWithCompletionHandler:^{
            PVLog(@"film: part frames=%lu code=%ld", (unsigned long)frames, (long)writer.error.code);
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
