// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVVoice.h"
#import "PVBookUI.h"
#import "PVLog.h"
#import "PVMenu.h"
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/message.h>

extern UIViewController *PVBizTop(void);

// The same shape Zalo's own recorder makes: mono AAC, 44.1 kHz, 64 kbit/s.
static const double kRate = 44100, kLongest = 300;   // five minutes at most
static const UInt32 kBits = 64000;

// Zalo's own classes, declared only so the compiler knows the shapes (never
// linked or messaged by these names).
@interface PVZaloAudioItem : NSObject
- (instancetype)initWithFileId:(long long)fileId mediaId:(NSString *)mediaId clientId:(NSString *)clientId filePath:(NSString *)path;
- (void)setDuration:(double)seconds;
- (void)setFileSize:(long long)bytes;
@end
@interface NSObject (PVZaloVoice)
- (void)addSendingVoiceWithAudioItem:(id)item fileLink:(id)link uploading:(BOOL)uploading source:(long long)source;
@end

static NSURL *voiceFolder(void) {
    NSURL *base = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *folder = [base URLByAppendingPathComponent:@"PVVoice" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    return folder;
}

// Sent files are only needed until Zalo has uploaded them.
static void sweep(void) {
    NSDate *old = [NSDate dateWithTimeIntervalSinceNow:-7 * 86400];
    for (NSURL *file in [NSFileManager.defaultManager contentsOfDirectoryAtURL:voiceFolder()
            includingPropertiesForKeys:@[ NSURLContentModificationDateKey ] options:0 error:nil]) {
        NSDate *made = nil;
        [file getResourceValue:&made forKey:NSURLContentModificationDateKey error:nil];
        if (made && [made compare:old] == NSOrderedAscending) [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    }
}

NSString *PVXVoiceFile(id chat) {
    SEL type = NSSelectorFromString(@"mediatype"), name = NSSelectorFromString(@"mediaId");
    if (![chat respondsToSelector:type] || ![chat respondsToSelector:name]) return nil;
    if (((unsigned long long (*)(id, SEL))objc_msgSend)(chat, type) != 2) return nil;   // voice
    NSString *mediaId = ((id (*)(id, SEL))objc_msgSend)(chat, name);
    if (![mediaId isKindOfClass:NSString.class] || !mediaId.length || [mediaId containsString:@"/"]) return nil;
    NSString *path = [voiceFolder().path stringByAppendingPathComponent:[mediaId stringByAppendingPathExtension:@"aac"]];
    return [NSFileManager.defaultManager fileExistsAtPath:path] ? path : nil;
}

// The sound of any video or audio file as AAC, the kind Zalo records.
// Returns the length in seconds, 0 when nothing usable came out.
static double makeVoice(NSURL *source, NSURL *target, double rate, UInt32 bits, BOOL *shortened) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:source options:nil];
    NSArray<AVAssetTrack *> *tracks = [asset tracksWithMediaType:AVMediaTypeAudio];
    if (!tracks.count) return 0;
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:nil];
    if (!reader) return 0;
    NSDictionary *pcm = @{ AVFormatIDKey: @(kAudioFormatLinearPCM), AVSampleRateKey: @(rate), AVNumberOfChannelsKey: @1,
        AVLinearPCMBitDepthKey: @16, AVLinearPCMIsFloatKey: @NO, AVLinearPCMIsBigEndianKey: @NO, AVLinearPCMIsNonInterleaved: @NO };
    AVAssetReaderAudioMixOutput *output = [AVAssetReaderAudioMixOutput assetReaderAudioMixOutputWithAudioTracks:tracks audioSettings:pcm];
    if (![reader canAddOutput:output]) return 0;
    [reader addOutput:output];
    reader.timeRange = CMTimeRangeMake(kCMTimeZero, CMTimeMakeWithSeconds(kLongest, 600));
    if (shortened) *shortened = CMTimeGetSeconds(asset.duration) > kLongest + .5;

    AudioStreamBasicDescription aac = { .mSampleRate = rate, .mFormatID = kAudioFormatMPEG4AAC,
        .mChannelsPerFrame = 1, .mFramesPerPacket = 1024 };
    AudioStreamBasicDescription raw = { .mSampleRate = rate, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, .mChannelsPerFrame = 1,
        .mBitsPerChannel = 16, .mBytesPerFrame = 2, .mFramesPerPacket = 1, .mBytesPerPacket = 2 };
    ExtAudioFileRef file = NULL;
    if (ExtAudioFileCreateWithURL((__bridge CFURLRef)target, kAudioFileAAC_ADTSType, &aac, NULL,
                                  kAudioFileFlags_EraseFile, &file) != noErr) return 0;
    BOOL good = ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, sizeof raw, &raw) == noErr;
    AudioConverterRef converter = NULL;
    UInt32 size = sizeof converter;
    if (good && ExtAudioFileGetProperty(file, kExtAudioFileProperty_AudioConverter, &size, &converter) == noErr && converter &&
        AudioConverterSetProperty(converter, kAudioConverterEncodeBitRate, sizeof bits, &bits) == noErr) {
        CFArrayRef none = NULL;   // tells the file that the converter changed
        ExtAudioFileSetProperty(file, kExtAudioFileProperty_ConverterConfig, sizeof none, &none);
    }
    good = good && [reader startReading];
    unsigned long long frames = 0;
    while (good) {
        @autoreleasepool {
            CMSampleBufferRef sample = [output copyNextSampleBuffer];
            if (!sample) break;
            CMBlockBufferRef block = CMSampleBufferGetDataBuffer(sample);
            size_t length = block ? CMBlockBufferGetDataLength(block) : 0;
            if (length >= 2) {
                NSMutableData *data = [NSMutableData dataWithLength:length];
                good = CMBlockBufferCopyDataBytes(block, 0, length, data.mutableBytes) == kCMBlockBufferNoErr;
                AudioBufferList list = { 1, { { 1, (UInt32)length, data.mutableBytes } } };
                if (good) good = ExtAudioFileWrite(file, (UInt32)(length / 2), &list) == noErr;
                frames += length / 2;
            }
            CFRelease(sample);
        }
    }
    good = good && reader.status == AVAssetReaderStatusCompleted;
    if (ExtAudioFileDispose(file) != noErr) good = NO;
    return good ? frames / rate : 0;
}

@interface NSObject (PVZaloResend)
- (void)retrySendChatWithChatEntity:(id)chat entryPoint:(id)entry;
- (id)richMsgNormal;
@end

@interface PVVoice () <PHPickerViewControllerDelegate, UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController *chat;
@end

// What is on its way, by file name: the message, the chat screen, and whether a
// lighter copy has been tried.
@interface PVVoiceTrip : NSObject
@property (nonatomic, weak) id message;
@property (nonatomic, weak) UIViewController *chat;
@property (nonatomic) BOOL lighter;
@end
@implementation PVVoiceTrip
@end
static NSMutableDictionary<NSString *, PVVoiceTrip *> *trips(void) {
    static NSMutableDictionary *all; static dispatch_once_t once;
    dispatch_once(&once, ^{ all = [NSMutableDictionary dictionary]; });
    return all;
}

void PVXVoiceOnItsWay(id chat, NSString *path) {
    @synchronized (trips()) { trips()[path.lastPathComponent].message = chat; }
}

static NSError *errorIn(id info) {
    if ([info isKindOfClass:NSError.class]) return info;
    if ([info isKindOfClass:NSDictionary.class])
        for (id value in [(NSDictionary *)info allValues]) if ([value isKindOfClass:NSError.class]) return value;
    return nil;
}

// Codes and domains only: no names, links or text.
static NSString *codes(NSError *error) {
    NSMutableArray *parts = [NSMutableArray array];
    for (int i = 0; error && i < 4; i++) {
        [parts addObject:[NSString stringWithFormat:@"%@/%ld", error.domain, (long)error.code]];
        id under = error.userInfo[NSUnderlyingErrorKey];
        error = [under isKindOfClass:NSError.class] ? under : nil;
    }
    return parts.count ? [parts componentsJoinedByString:@" < "] : @"none";
}

void PVXVoiceRefused(NSString *path, id info) {
    if (![path containsString:@"/PVVoice/"]) return;
    NSString *name = path.lastPathComponent;
    PVLog(@"voice: upload failed error=%@", codes(errorIn(info)));
    PVVoiceTrip *trip = nil;
    @synchronized (trips()) {
        trip = trips()[name];
        if (!trip || trip.lighter) return;
        trip.lighter = YES;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSURL *file = [NSURL fileURLWithPath:path];
        NSURL *small = [file.URLByDeletingLastPathComponent URLByAppendingPathComponent:[@"nhe-" stringByAppendingString:name]];
        double length = CMTimeGetSeconds([AVURLAsset URLAssetWithURL:file options:nil].duration);
        if (!(length > 0)) length = kLongest;
        UInt32 bits = (UInt32)MAX(16000, MIN(32000, 280000 * 8 / length));
        double seconds = makeVoice(file, small, bits < 24000 ? 16000 : 22050, bits, NULL);
        long long bytes = [[NSFileManager.defaultManager attributesOfItemAtPath:small.path error:nil][NSFileSize] longLongValue];
        BOOL placed = seconds >= 1 && bytes > 0 && rename(small.fileSystemRepresentation, file.fileSystemRepresentation) == 0;
        if (!placed) [NSFileManager.defaultManager removeItemAtURL:small error:nil];
        PVLog(@"voice: lighter copy sec=%d bytes=%lld placed=%d", (int)seconds, bytes, placed);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            id message = trip.message;
            UIViewController *chat = trip.chat;
            if (!placed || !message || !chat.viewIfLoaded.window ||
                ![chat respondsToSelector:@selector(retrySendChatWithChatEntity:entryPoint:)]) {
                [PVBookUI toast:@"Chưa gửi được giọng nói. Chạm vào tin đó để gửi lại"];
                return;
            }
            @try {
                id content = [message respondsToSelector:@selector(richMsgNormal)] ? [message richMsgNormal] : nil;
                if ([content respondsToSelector:@selector(setFileSize:)]) [(PVZaloAudioItem *)content setFileSize:bytes];
                [(id)chat retrySendChatWithChatEntity:message entryPoint:@"pv_voice"];
                PVLog(@"voice: sent again");
            } @catch (NSException *e) { PVLog(@"voice: failed step=again"); }
        });
    });
}

// The answer to the message itself, after the sound has been uploaded.
void PVXVoiceAnswered(id chat, BOOL success, id error) {
    if (!PVXVoiceFile(chat)) return;
    PVLog(@"voice: message sent=%d error=%@", success, success ? @"none" : codes(errorIn(error)));
}

// The question must not be put on a picker that is still sliding away: it would
// leave with it (short clips are converted faster than the picker closes).
static void askWhenSettled(UIViewController *alert, int left) {
    UIViewController *top = PVBizTop();
    BOOL moving = !top || top.isBeingDismissed || top.isBeingPresented || top.transitionCoordinator ||
        [top isKindOfClass:PHPickerViewController.class] || [top isKindOfClass:UIDocumentPickerViewController.class];
    if (moving && left > 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            askWhenSettled(alert, left - 1);
        });
        return;
    }
    PVLog(@"voice: asking on=%@", NSStringFromClass(top.class));
    [top presentViewController:alert animated:YES completion:nil];
}

static PVVoice *gPicking;   // the pickers hold their delegate weakly

@implementation PVVoice

+ (BOOL)canSendFrom:(UIViewController *)chat {
    return [chat respondsToSelector:@selector(addSendingVoiceWithAudioItem:fileLink:uploading:source:)] &&
           (NSClassFromString(@"_TtC15CommFeatureBase9AudioItem") != nil);
}

+ (void)offerFrom:(UIViewController *)chat {
    if (![self canSendFrom:chat]) { [PVBookUI toast:@"Chat này không gửi được tin thoại"]; return; }
    PVVoice *picking = [PVVoice new];
    picking.chat = chat;
    gPicking = picking;
    PVMenuItem *video = [PVMenuItem row:@"Video trong Ảnh" symbol:@"video.fill" tone:PVTonePink value:nil tap:^(UIView *from) {
        PHPickerConfiguration *config = [PHPickerConfiguration new];
        config.filter = [PHPickerFilter videosFilter];
        config.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
        picker.delegate = picking;
        [PVBizTop() presentViewController:picker animated:YES completion:nil];
    }];
    video.detail = @"Lấy tiếng trong video đã quay hoặc đã lưu";
    PVMenuItem *file = [PVMenuItem row:@"Tệp âm thanh, video" symbol:@"folder.fill" tone:PVToneBlue value:nil tap:^(UIView *from) {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
            initForOpeningContentTypes:@[ UTTypeAudio, UTTypeMovie ] asCopy:YES];
        picker.delegate = picking;
        [PVBizTop() presentViewController:picker animated:YES completion:nil];
    }];
    file.detail = @"MP3, M4A, WAV, MP4… trong ứng dụng Tệp";
    PVMenuPresent(PVBizTop(), @"Gửi giọng nói", @[
        [PVMenuSection title:@"Lấy tiếng từ" style:PVMenuRows items:@[ video, file ] footer:@"Người nhận thấy như một tin thoại bình thường. Lấy tối đa 5 phút đầu, và hỏi lại trước khi gửi."] ]);
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    NSItemProvider *item = results.firstObject.itemProvider;
    if (!item) return;
    [PVBookUI toast:@"Đang tách tiếng…"];
    // The file is gone once this block returns, so the work happens inside it.
    [item loadFileRepresentationForTypeIdentifier:UTTypeMovie.identifier completionHandler:^(NSURL *url, NSError *error) {
        [self convert:url];
    }];
}

- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    [PVBookUI toast:@"Đang tách tiếng…"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ [self convert:url]; });
}

- (void)convert:(NSURL *)source {
    sweep();
    long long stamp = (long long)(NSDate.date.timeIntervalSince1970 * 1000);
    NSString *mediaId = [NSString stringWithFormat:@"%lld", stamp];
    NSURL *target = [voiceFolder() URLByAppendingPathComponent:[mediaId stringByAppendingPathExtension:@"aac"]];
    BOOL shortened = NO;
    double seconds = source ? makeVoice(source, target, kRate, kBits, &shortened) : 0;
    long long bytes = [[NSFileManager.defaultManager attributesOfItemAtPath:target.path error:nil][NSFileSize] longLongValue];
    PVLog(@"voice: converted sec=%d bytes=%lld", (int)seconds, bytes);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (seconds < 1 || bytes <= 0) {
            [NSFileManager.defaultManager removeItemAtURL:target error:nil];
            [PVBookUI toast:@"Không lấy được tiếng từ file này (không có tiếng, ngắn hơn 1 giây, hoặc định dạng lạ)"];
            return;
        }
        int whole = (int)(seconds + .5);
        NSString *ask = [NSString stringWithFormat:@"Dài %d:%02d%@", whole / 60, whole % 60,
                         shortened ? @" (đã cắt còn 5 phút đầu)" : @""];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Gửi tin thoại vào chat này?"
            message:ask preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
            PVLog(@"voice: cancelled");
            [NSFileManager.defaultManager removeItemAtURL:target error:nil];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"Gửi" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self send:target mediaId:mediaId stamp:stamp seconds:seconds bytes:bytes];
        }]];
        askWhenSettled(alert, 40);
    });
}

// Handed to the same method Zalo uses after a recording: it draws the wave,
// adds the message and, having no link yet, uploads the file.
- (void)send:(NSURL *)file mediaId:(NSString *)mediaId stamp:(long long)stamp seconds:(double)seconds bytes:(long long)bytes {
    UIViewController *chat = self.chat;
    if (!chat.viewIfLoaded.window || ![PVVoice canSendFrom:chat]) {
        PVLog(@"voice: failed step=closed");
        [PVBookUI toast:@"Chat đã đóng, chưa gửi. Mở lại chat rồi chọn lại"];
        return;
    }
    @try {
        Class type = NSClassFromString(@"_TtC15CommFeatureBase9AudioItem");
        PVZaloAudioItem *item = [(PVZaloAudioItem *)[type alloc] initWithFileId:stamp mediaId:mediaId clientId:nil filePath:file.path];
        if (!item) { [PVBookUI toast:@"Zalo không nhận file này"]; PVLog(@"voice: failed step=item"); return; }
        [item setDuration:seconds];
        [item setFileSize:bytes];
        PVVoiceTrip *trip = [PVVoiceTrip new];
        trip.chat = chat;
        @synchronized (trips()) { trips()[file.lastPathComponent] = trip; }
        [(id)chat addSendingVoiceWithAudioItem:item fileLink:nil uploading:NO source:0];
        PVLog(@"voice: queued");
    } @catch (NSException *e) {
        PVLog(@"voice: failed step=send");
        [PVBookUI toast:@"Không gửi được, hãy xuất nhật ký lỗi gửi lại"];
    }
}
@end
