// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVVoice.h"
#import "PVBookUI.h"
#import "PVLog.h"
#import "PVMenu.h"
#import "PVCallGuard.h"
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/message.h>

extern UIViewController *PVBizTop(void);

// The same shape Zalo's own recorder makes: mono AAC, 44.1 kHz, 64 kbit/s.
static const double kRate = 44100, kLongest = 300;   // five minutes at most
static const UInt32 kBits = 64000;
// Zalo sends its own recordings in small pieces while they are made. A finished file goes
// up in one piece instead, and there 312 891 bytes passed while 321 910 were refused at
// once, every time. So each message stays below this, and a long clip becomes several.
static const double kMostBytes = 290000, kPart = 95;
static UInt32 bitsFor(double seconds) { return (UInt32)MIN(kBits, kMostBytes * 8 / MAX(1, seconds)); }
static double rateFor(UInt32 bits) { return bits >= 48000 ? kRate : bits >= 32000 ? 32000 : bits >= 24000 ? 22050 : 16000; }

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
static double makeVoice(NSURL *source, NSURL *target, double rate, UInt32 bits, double from, double length) {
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
    reader.timeRange = CMTimeRangeMake(CMTimeMakeWithSeconds(from, 600), CMTimeMakeWithSeconds(length, 600));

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
    if (!PVXVoiceOurs(path)) return;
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
        UInt32 bits = (UInt32)MAX(12000, MIN(24000, 140000 * 8 / length));
        double seconds = makeVoice(file, small, 16000, bits, 0, kLongest);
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

// The question before sending. It was an alert that waited for the picker to leave, and in
// both logs it never came. A card on the window itself does not depend on any screen.
@interface PVVoiceCard : UIView
@property (nonatomic, copy) void (^answer)(BOOL send);
@property (nonatomic, strong) NSURL *sound;
@end
@implementation PVVoiceCard {
    AVAudioPlayer *_player;
    UIButton *_hear;
}
- (instancetype)initWithTitle:(NSString *)title text:(NSString *)text {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:.42];
    self.accessibilityViewIsModal = YES;
    UIView *card = [UIView new];
    card.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    card.layer.cornerRadius = 26;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    UILabel *(^label)(NSString *, UIFont *, UIColor *) = ^UILabel *(NSString *words, UIFont *font, UIColor *color) {
        UILabel *l = [UILabel new];
        l.text = words; l.font = font; l.textColor = color; l.numberOfLines = 0; l.textAlignment = NSTextAlignmentCenter;
        return l;
    };
    UIButton *(^button)(NSString *, BOOL, SEL) = ^UIButton *(NSString *words, BOOL main, SEL action) {
        UIButtonConfiguration *look = main ? UIButtonConfiguration.filledButtonConfiguration : UIButtonConfiguration.grayButtonConfiguration;
        look.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        look.attributedTitle = [[NSAttributedString alloc] initWithString:words attributes:@{ NSFontAttributeName: [UIFont systemFontOfSize:19 weight:UIFontWeightSemibold] }];
        if (main) look.baseBackgroundColor = [UIColor colorWithRed:1 green:.42 blue:.07 alpha:1];
        UIButton *b = [UIButton buttonWithConfiguration:look primaryAction:nil];
        [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
        [b.heightAnchor constraintEqualToConstant:52].active = YES;
        return b;
    };
    UIStackView *buttons = [[UIStackView alloc] initWithArrangedSubviews:@[ button(@"Huỷ", NO, @selector(no)), button(@"Gửi", YES, @selector(yes)) ]];
    buttons.spacing = 12; buttons.distribution = UIStackViewDistributionFillEqually;
    UIStackView *all = [[UIStackView alloc] initWithArrangedSubviews:@[ label(title, [UIFont systemFontOfSize:21 weight:UIFontWeightBold], UIColor.labelColor),
        label(text, [UIFont systemFontOfSize:17], UIColor.secondaryLabelColor), _hear = button(@"Nghe thử", NO, @selector(hear)), buttons ]];
    all.axis = UILayoutConstraintAxisVertical; all.spacing = 10;
    [all setCustomSpacing:20 afterView:all.arrangedSubviews[1]];
    [all setCustomSpacing:12 afterView:_hear];
    card.translatesAutoresizingMaskIntoConstraints = all.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:all]; [self addSubview:card];
    NSLayoutConstraint *wide = [card.widthAnchor constraintEqualToAnchor:self.widthAnchor constant:-44];
    wide.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:self.centerXAnchor], [card.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        wide, [card.widthAnchor constraintLessThanOrEqualToConstant:400],
        [all.topAnchor constraintEqualToAnchor:card.topAnchor constant:24], [all.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-20],
        [all.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:20], [all.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-20],
    ]];
    return self;
}
- (void)say:(NSString *)words {
    UIButtonConfiguration *look = _hear.configuration;
    look.attributedTitle = [[NSAttributedString alloc] initWithString:words attributes:@{ NSFontAttributeName: [UIFont systemFontOfSize:19 weight:UIFontWeightSemibold] }];
    _hear.configuration = look;
}
- (void)hear {
    if (_player) { [self quiet]; return; }
    if (PVCallNear()) { [PVBookUI toast:@"Đang có cuộc gọi, chưa nghe thử được"]; return; }
    AVAudioPlayer *player = self.sound ? [[AVAudioPlayer alloc] initWithContentsOfURL:self.sound error:nil] : nil;
    if (!player) { [PVBookUI toast:@"Không nghe thử được, vẫn gửi được"]; return; }
    _player = player;
    [self say:@"Dừng"];
    __weak PVVoiceCard *me = self;
    dispatch_async(PVAudioQueue(), ^{            // starting the phone's sound can take a moment
        [AVAudioSession.sharedInstance setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault options:0 error:nil];
        [AVAudioSession.sharedInstance setActive:YES error:nil];
        [player play];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((player.duration + .6) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        PVVoiceCard *card = me;
        if (card && card->_player == player) [card quiet];
    });
}
- (void)quiet {
    AVAudioPlayer *player = _player;
    _player = nil;
    if (!player) return;
    [self say:@"Nghe thử"];
    dispatch_async(PVAudioQueue(), ^{
        [player stop];
        if (!PVCallNear()) [AVAudioSession.sharedInstance setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
    });
}
- (void)done:(BOOL)send {
    [self quiet];
    void (^answer)(BOOL) = self.answer;
    self.answer = nil;
    [self removeFromSuperview];
    if (answer) answer(send);
}
- (void)yes { [self done:YES]; }
- (void)no { [self done:NO]; }
@end
// On the chat's own window at once, above a picker that is still leaving. Only a chat that is
// not on screen at the moment is waited for, and then the window in front has to do.
static void ask(NSString *title, NSString *text, NSURL *sound, UIViewController *chat, int left, void (^answer)(BOOL send)) {
    UIWindow *window = chat.viewIfLoaded.window;
    UIViewController *front = PVBizTop();
    if (!window && left > 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ ask(title, text, sound, chat, left - 1, answer); });
        return;
    }
    if (!window) window = front.viewIfLoaded.window;
    PVLog(@"voice: asking window=%d left=%d", window != nil, left);
    if (!window) { [PVBookUI toast:@"Chưa hỏi được. Mở lại chat rồi chọn lại"]; answer(NO); return; }
    [window endEditing:YES];
    PVVoiceCard *card = [[PVVoiceCard alloc] initWithTitle:title text:text];
    card.answer = answer;
    card.sound = sound;
    card.frame = window.bounds;
    card.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    card.layer.zPosition = 1000;
    card.alpha = 0;
    [window addSubview:card];
    [UIView animateWithDuration:.2 animations:^{ card.alpha = 1; }];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, card);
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
        [PVMenuSection title:@"Lấy tiếng từ" style:PVMenuRows items:@[ video, file ] footer:@"Người nhận thấy như một tin thoại bình thường. Lấy tối đa 5 phút đầu, clip dài hơn một phút rưỡi được chia thành nhiều tin. Zalỏ hỏi lại trước khi gửi."] ]);
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    PVLog(@"voice: picked n=%d", (int)results.count);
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
    double whole = source ? CMTimeGetSeconds([AVURLAsset URLAssetWithURL:source options:nil].duration) : 0;
    if (!(whole > 0)) whole = 0;   // also not-a-number
    BOOL shortened = whole > kLongest + .5;
    double total = MIN(whole, kLongest);
    int count = MAX(1, (int)ceil(total / kPart));
    double each = total / count;
    UInt32 bits = bitsFor(each);
    NSMutableArray<NSDictionary *> *parts = [NSMutableArray array];
    double seconds = 0;
    for (int i = 0; i < count && total > 0; i++) {
        NSString *mediaId = [NSString stringWithFormat:@"%lld", stamp + i];
        NSURL *target = [voiceFolder() URLByAppendingPathComponent:[mediaId stringByAppendingPathExtension:@"aac"]];
        double length = makeVoice(source, target, rateFor(bits), bits, i * each, each);
        long long bytes = [[NSFileManager.defaultManager attributesOfItemAtPath:target.path error:nil][NSFileSize] longLongValue];
        PVLog(@"voice: converted part=%d/%d sec=%d bytes=%lld", i + 1, count, (int)length, bytes);
        if (length < 1 || bytes <= 0) { [NSFileManager.defaultManager removeItemAtURL:target error:nil]; continue; }
        seconds += length;
        [parts addObject:@{ @"file": target, @"id": mediaId, @"stamp": @(stamp + i), @"sec": @(length), @"bytes": @(bytes) }];
    }
    // In one log the app went silent right here. If it does so again, the log says where.
    __block _Atomic BOOL reached = NO;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        if (reached) return;
        PVLog(@"voice: main silent");
        PVMainTrace();
    });
    void (^drop)(void) = ^{ for (NSDictionary *part in parts) [NSFileManager.defaultManager removeItemAtURL:part[@"file"] error:nil]; };
    dispatch_async(dispatch_get_main_queue(), ^{
        reached = YES;
        if (!parts.count) {
            [PVBookUI toast:@"Không lấy được tiếng từ file này (không có tiếng, ngắn hơn 1 giây, hoặc định dạng lạ)"];
            return;
        }
        int all = (int)(seconds + .5);
        NSMutableString *ask_text = [NSMutableString stringWithFormat:@"Dài %d:%02d", all / 60, all % 60];
        if (shortened) [ask_text appendString:@", đã cắt còn 5 phút đầu"];
        if (parts.count > 1) [ask_text appendFormat:@".\nGửi thành %lu tin nối nhau để Zalo dễ nhận hơn.", (unsigned long)parts.count];
        ask(@"Gửi tin thoại vào chat này?", ask_text, parts.firstObject[@"file"], self.chat, 40, ^(BOOL send) {
            if (!send) { PVLog(@"voice: cancelled"); drop(); return; }
            [parts enumerateObjectsUsingBlock:^(NSDictionary *part, NSUInteger i, BOOL *stop) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [self send:part[@"file"] mediaId:part[@"id"] stamp:[part[@"stamp"] longLongValue]
                        seconds:[part[@"sec"] doubleValue] bytes:[part[@"bytes"] longLongValue]];
                });
            }];
        });
    });
}

// Zalo's own name for a message's file is made of the sender and the message's number, and the
// file lies where Zalo looks for it: as after a recording. The number used to be the time of
// day and the file lay in a folder of ours. nil when a part of it is missing in this version.
static id told(id who, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    return [who respondsToSelector:sel] ? ((id (*)(id, SEL))objc_msgSend)(who, sel) : nil;
}
static NSDictionary *zaloPlace(UIViewController *chat) {
    id session = told(NSClassFromString(@"UXSessionContext"), @"manager");
    NSString *me = told(session, @"userId"), *peer = told(chat, @"rt_threadId");
    SEL clock = NSSelectorFromString(@"uniqueServerTime"), kind = NSSelectorFromString(@"rt_messageType"),
        name = NSSelectorFromString(@"createMediaIdWithFuid:clientId:"),
        make = NSSelectorFromString(@"initWithOwnerId:withThreadId:withMessageType:withMediaId:withMediaType:withBubbleLayoutType:withAudioType:saveThumbPhotoToTemp:");
    Class namer = NSClassFromString(@"_TtC14ChatFoundation18ZAMediaIdGenerator"), place = NSClassFromString(@"ChatResourcePath");
    if (![me isKindOfClass:NSString.class] || !me.longLongValue || ![peer isKindOfClass:NSString.class] || !peer.length ||
        ![session respondsToSelector:clock] || ![chat respondsToSelector:kind] || ![namer respondsToSelector:name] ||
        ![place instancesRespondToSelector:make]) return nil;
    long long number = (long long)((double (*)(id, SEL))objc_msgSend)(session, clock);
    if (number <= 0) return nil;
    NSString *mediaId = ((id (*)(id, SEL, long long, long long))objc_msgSend)(namer, name, me.longLongValue, number);
    if (![mediaId isKindOfClass:NSString.class] || !mediaId.length || [mediaId containsString:@"/"]) return nil;
    int type = ((int (*)(id, SEL))objc_msgSend)(chat, kind);
    id where = ((id (*)(id, SEL, id, id, unsigned long long, id, int, int, int, BOOL))objc_msgSend)
        ([place alloc], make, me, peer, (unsigned long long)type, mediaId, 2, 0, 2, NO);   // 2 and 2: a voice message, AAC
    NSString *path = told(where, @"absolutePath");
    BOOL good = [path isKindOfClass:NSString.class] && path.isAbsolutePath && [path.pathExtension.lowercaseString isEqualToString:@"aac"];
    SEL file = NSSelectorFromString(@"generateFileID");
    Class numbers = NSClassFromString(@"UploadFile");
    long long fileId = [numbers respondsToSelector:file] ? ((int (*)(id, SEL))objc_msgSend)(numbers, file) : number;
    return @{ @"id": mediaId, @"client": [NSString stringWithFormat:@"%lld", number], @"file": @(fileId), @"path": good ? path : @"" };
}
BOOL PVXVoiceOurs(NSString *path) {
    if (![path isKindOfClass:NSString.class] || !path.length) return NO;
    if ([path containsString:@"/PVVoice/"]) return YES;
    @synchronized (trips()) { return trips()[path.lastPathComponent] != nil; }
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
        NSFileManager *files = NSFileManager.defaultManager;
        NSDictionary *zalo = zaloPlace(chat);
        NSString *client = nil, *path = file.path;
        BOOL theirs = NO;
        if (zalo) {
            // Our copy goes by the same name: it is what a second try reads if Zalo lost its own.
            NSURL *kept = [voiceFolder() URLByAppendingPathComponent:[zalo[@"id"] stringByAppendingPathExtension:@"aac"]];
            [files removeItemAtURL:kept error:nil];
            if ([files moveItemAtURL:file toURL:kept error:nil]) {
                file = kept; path = kept.path; mediaId = zalo[@"id"]; client = zalo[@"client"]; stamp = [zalo[@"file"] longLongValue];
                NSString *place = zalo[@"path"];
                if (place.length) {
                    [files createDirectoryAtPath:place.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
                    [files removeItemAtPath:place error:nil];
                    if ([files copyItemAtPath:kept.path toPath:place error:nil]) { path = place; theirs = YES; }
                }
            }
        }
        PVLog(@"voice: named by zalo=%d placed=%d", client != nil, theirs);
        PVZaloAudioItem *item = [(PVZaloAudioItem *)[type alloc] initWithFileId:stamp mediaId:mediaId clientId:client filePath:path];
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
