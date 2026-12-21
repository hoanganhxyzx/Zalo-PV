// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVVoice.h"
#import "PVBookUI.h"
#import "PVLog.h"
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/message.h>

extern UIViewController *PVBizTop(void);

static const double kRate = 32000, kLongest = 300;   // mono; five minutes at most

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
static double makeVoice(NSURL *source, NSURL *target, BOOL *shortened) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:source options:nil];
    NSArray<AVAssetTrack *> *tracks = [asset tracksWithMediaType:AVMediaTypeAudio];
    if (!tracks.count) return 0;
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:nil];
    if (!reader) return 0;
    NSDictionary *pcm = @{ AVFormatIDKey: @(kAudioFormatLinearPCM), AVSampleRateKey: @(kRate), AVNumberOfChannelsKey: @1,
        AVLinearPCMBitDepthKey: @16, AVLinearPCMIsFloatKey: @NO, AVLinearPCMIsBigEndianKey: @NO, AVLinearPCMIsNonInterleaved: @NO };
    AVAssetReaderAudioMixOutput *output = [AVAssetReaderAudioMixOutput assetReaderAudioMixOutputWithAudioTracks:tracks audioSettings:pcm];
    if (![reader canAddOutput:output]) return 0;
    [reader addOutput:output];
    reader.timeRange = CMTimeRangeMake(kCMTimeZero, CMTimeMakeWithSeconds(kLongest, 600));
    if (shortened) *shortened = CMTimeGetSeconds(asset.duration) > kLongest + .5;

    AudioStreamBasicDescription aac = { .mSampleRate = kRate, .mFormatID = kAudioFormatMPEG4AAC,
        .mChannelsPerFrame = 1, .mFramesPerPacket = 1024 };
    AudioStreamBasicDescription raw = { .mSampleRate = kRate, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, .mChannelsPerFrame = 1,
        .mBitsPerChannel = 16, .mBytesPerFrame = 2, .mFramesPerPacket = 1, .mBytesPerPacket = 2 };
    ExtAudioFileRef file = NULL;
    if (ExtAudioFileCreateWithURL((__bridge CFURLRef)target, kAudioFileAAC_ADTSType, &aac, NULL,
                                  kAudioFileFlags_EraseFile, &file) != noErr) return 0;
    BOOL good = ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, sizeof raw, &raw) == noErr &&
                [reader startReading];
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
    return good ? frames / kRate : 0;
}

@interface PVVoice () <PHPickerViewControllerDelegate, UIDocumentPickerDelegate>
@property (nonatomic, weak) UIViewController *chat;
@end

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
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Gửi thành tin thoại"
        message:@"Lấy tiếng của video hoặc file âm thanh, tối đa 5 phút." preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Video trong Ảnh" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        PHPickerConfiguration *config = [PHPickerConfiguration new];
        config.filter = [PHPickerFilter videosFilter];
        config.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
        picker.delegate = picking;
        [PVBizTop() presentViewController:picker animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"File trong Tệp" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
            initForOpeningContentTypes:@[ UTTypeAudio, UTTypeMovie ] asCopy:YES];
        picker.delegate = picking;
        [PVBizTop() presentViewController:picker animated:YES completion:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = chat.view;
    [PVBizTop() presentViewController:sheet animated:YES completion:nil];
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
    double seconds = source ? makeVoice(source, target, &shortened) : 0;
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
            [NSFileManager.defaultManager removeItemAtURL:target error:nil];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"Gửi" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [self send:target mediaId:mediaId stamp:stamp seconds:seconds bytes:bytes];
        }]];
        [PVBizTop() presentViewController:alert animated:YES completion:nil];
    });
}

// Handed to the same method Zalo uses after a recording: it draws the wave,
// adds the message and, having no link yet, uploads the file.
- (void)send:(NSURL *)file mediaId:(NSString *)mediaId stamp:(long long)stamp seconds:(double)seconds bytes:(long long)bytes {
    UIViewController *chat = self.chat;
    if (!chat.viewIfLoaded.window || ![PVVoice canSendFrom:chat]) { [PVBookUI toast:@"Chat đã đóng, chưa gửi"]; return; }
    @try {
        Class type = NSClassFromString(@"_TtC15CommFeatureBase9AudioItem");
        PVZaloAudioItem *item = [(PVZaloAudioItem *)[type alloc] initWithFileId:stamp mediaId:mediaId clientId:nil filePath:file.path];
        if (!item) { [PVBookUI toast:@"Zalo không nhận file này"]; PVLog(@"voice: failed step=item"); return; }
        [item setDuration:seconds];
        [item setFileSize:bytes];
        [(id)chat addSendingVoiceWithAudioItem:item fileLink:nil uploading:NO source:0];
        PVLog(@"voice: queued");
    } @catch (NSException *e) {
        PVLog(@"voice: failed step=send");
        [PVBookUI toast:@"Không gửi được, hãy xuất nhật ký lỗi gửi lại"];
    }
}
@end
