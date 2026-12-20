// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version. See the LICENSE file at the root of this repository.

#import "PVMedia.h"
#import "PVCallUI.h"
@interface PVMedia (HLS)
- (void)saveHLS:(NSURL *)url from:(UIButton *)button;
@end
@interface PVMedia (Private)
- (void)saveVideo:(NSURL *)url from:(UIButton *)button;
@end
#include <malloc/malloc.h>
#include <CommonCrypto/CommonCryptor.h>
#import "PVBookUI.h"
#import "PVLog.h"
#import <Photos/Photos.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

NSString *const PVAdsKeyBlock = @"pvads.block";
NSString *const PVMediaKeySave = @"pvmedia.save";
NSString *const PVStoryKeyAnon = @"pvstory.anon";
NSString *const PVMediaKeyOriginal = @"pvmedia.original";
NSString *const PVLinkKeySafari = @"pvlink.safari";


static char kItemKey2, kCellDLKey, kTriedKey;

#pragma mark - Download feedback (like Facebook PV: no progress UI, a tick when done)

static void PVDownloadStarted(UIButton *b) {
    dispatch_async(dispatch_get_main_queue(), ^{ b.enabled = NO; b.alpha = 0.45; });
}

static void PVDownloadFinished(UIButton *b, BOOL ok, NSString *message) {
    dispatch_async(dispatch_get_main_queue(), ^{
        b.enabled = YES; b.alpha = 1;
        UINotificationFeedbackGenerator *h = [UINotificationFeedbackGenerator new];
        [h notificationOccurred:ok ? UINotificationFeedbackTypeSuccess : UINotificationFeedbackTypeError];
        if (b) {
            UIImage *old = [b imageForState:UIControlStateNormal];
            [b setImage:[UIImage systemImageNamed:ok ? @"checkmark" : @"xmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightBold]] forState:UIControlStateNormal];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [b setImage:old forState:UIControlStateNormal]; });
        }
        if (message.length) [PVBookUI toast:message];
    });
}

/// Download button styled like Facebook PV's: a white glyph with a soft shadow,
/// no background, sized like the viewer's own header controls.
static UIButton *PVMakeDownloadButton(Class cls) {
    UIButton *b = [cls buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(0, 0, 40, 40);
    b.tintColor = UIColor.whiteColor;
    [b setImage:[UIImage systemImageNamed:@"arrow.down.to.line" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    if (NSClassFromString(@"UIGlassEffect")) PVApplyGlass(b, 20, nil);   // Liquid Glass on iOS 26
    else b.backgroundColor = UIColor.clearColor;
    b.imageView.contentMode = UIViewContentModeScaleAspectFit;
    b.layer.shadowColor = UIColor.blackColor.CGColor;
    b.layer.shadowOpacity = 0.55; b.layer.shadowRadius = 3; b.layer.shadowOffset = CGSizeZero;
    b.exclusiveTouch = YES;
    b.accessibilityLabel = @"Tải về";
    return b;
}

/// Right-hand header column, one row under the viewer's own top-right control.
static CGPoint PVDownloadSpot(UIView *host) {
    UIEdgeInsets s = host.window ? host.window.safeAreaInsets : host.safeAreaInsets;
    return CGPointMake(host.bounds.size.width - s.right - 26, MAX(s.top, 20) + 41 + 44);
}

@implementation PVMedia {
    NSSet<Class> *_adClasses;
    NSMutableArray<NSDictionary *> *_videos;
    BOOL _block, _save, _anon, _original, _safari;
    NSURL *_zchURL; NSDate *_zchAt;   // what Zalo Video is playing now
}

+ (UIViewController *)videosController { return [NSClassFromString(@"PVVideosController") new]; }

+ (instancetype)shared {
    static PVMedia *m; static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [PVMedia new]; });
    return m;
}

- (void)start {
    [NSUserDefaults.standardUserDefaults registerDefaults:@{ PVAdsKeyBlock: @YES, PVMediaKeySave: @YES, PVStoryKeyAnon: @YES, PVMediaKeyOriginal: @YES, PVLinkKeySafari: @YES }];
    _videos = [NSMutableArray array];
    _block = [NSUserDefaults.standardUserDefaults boolForKey:PVAdsKeyBlock];
    _save = [NSUserDefaults.standardUserDefaults boolForKey:PVMediaKeySave];
    _anon = [NSUserDefaults.standardUserDefaults boolForKey:PVStoryKeyAnon];
    _original = [NSUserDefaults.standardUserDefaults boolForKey:PVMediaKeyOriginal];
    _safari = [NSUserDefaults.standardUserDefaults boolForKey:PVLinkKeySafari];
    [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
        self->_block = [NSUserDefaults.standardUserDefaults boolForKey:PVAdsKeyBlock];
        self->_save = [NSUserDefaults.standardUserDefaults boolForKey:PVMediaKeySave];
        self->_anon = [NSUserDefaults.standardUserDefaults boolForKey:PVStoryKeyAnon];
        self->_original = [NSUserDefaults.standardUserDefaults boolForKey:PVMediaKeyOriginal];
        self->_safari = [NSUserDefaults.standardUserDefaults boolForKey:PVLinkKeySafari];
    }];
    // Ad and promotion views in Zalo 26.12 (chat list banners, Nhật ký / Khám phá
    // feed ads, Video channel ads and sponsored comments).
    NSArray *names = @[
        @"AdsContentOverlayView", @"ZInstantFeedAdsView", @"ZAPromoteBanner", @"PromotionBubbleView", @"PromotionImageBubbleView",
        @"LocationOAAdsCell", @"GifAdsContentComponentController",
        @"_TtC8ZChannel16ZCHAdsBannerView", @"_TtC8ZChannel20ZCHCommentAdsBoxView", @"_TtC8ZChannel25ZCHNativeAdsContainerView",
        @"_TtC8ZChannel26ZCHCommentAdsContainerView", @"_TtC8ZChannel19ZCHNativeAdsBoxView", @"_TtC8ZChannel16ZCHAdsCTABoxView",
        @"_TtC8ZChannel23ZCHAdsCTAMessageBoxView", @"_TtC8ZChannel20ZCHAdsSponsorTagView", @"_TtC8ZChannel28ZCHPlayerCellVideoAdsCTAView",
        @"_TtC8ZChannel32ZCHPlayerCellPromotedCommentView", @"_TtC8ZChannel30ZCHLiveStreamPromoteBannerView",
        @"_TtC8ZChannel26ZCHLiveStreamPromotionView",
    ];
    NSMutableSet *set = [NSMutableSet set];
    for (NSString *n in names) { Class c = NSClassFromString(n); if (c) [set addObject:c]; }
    _adClasses = set;
    PVLog(@"ads: %lu of %lu ad view classes found", (unsigned long)set.count, (unsigned long)names.count);
}

- (BOOL)blockAds { return _block; }
- (BOOL)allowSave { return _save; }
- (BOOL)anonStory { return _anon; }
- (BOOL)sendOriginal { return _original; }
- (BOOL)linksInSafari { return _safari; }

/// Zalo / VNG pages stay inside Zalo (log-in checks, Zalo Pay, mini apps, OA).
static BOOL PVIsZaloHost(NSString *host) {
    host = host.lowercaseString;
    if (!host.length) return YES;
    for (NSString *s in @[ @"zalo.me", @"zaloapp.com", @"zalo.vn", @"zalopay.vn", @"zalopay.com.vn", @"zadn.vn", @"zdn.vn",
                           @"zingmp3.vn", @"zing.vn", @"vng.com.vn", @"zaloweb.me", @"zalo.cloud", @"zaloplatforms.com", @"zalo.ai" ])
        if ([host isEqualToString:s] || [host hasSuffix:[@"." stringByAppendingString:s]]) return YES;
    return NO;
}

- (BOOL)openInSafariIfExternal:(id)u {
    if (!_safari || !u) return NO;
    NSURL *url = [u isKindOfClass:NSURL.class] ? u : ([u isKindOfClass:NSString.class] ? [NSURL URLWithString:[(NSString *)u stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]] : nil);
    NSString *scheme = url.scheme.lowercaseString;
    if (!([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"]) || PVIsZaloHost(url.host)) return NO;
    PVLog(@"links: open in Safari %@", url.host);
    dispatch_async(dispatch_get_main_queue(), ^{ [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil]; });
    return YES;
}

- (BOOL)isAdView:(UIView *)v {
    if (!_adClasses.count) return NO;
    for (Class c = object_getClass(v); c && c != UIView.class; c = class_getSuperclass(c))
        if ([_adClasses containsObject:c]) return YES;
    return NO;
}

#pragma mark - Videos

- (void)noteVideoURL:(NSURL *)url {
    if (!url) return;
    static NSMutableSet *seen; if (!seen) seen = [NSMutableSet set];
    if (![seen containsObject:url]) { [seen addObject:url]; PVLog(@"video: playing %@://%@ ext=%@", url.scheme, url.host, url.pathExtension); }
    NSString *ext = url.pathExtension.lowercaseString;
    if ([@[ @"m4a", @"aac", @"mp3", @"wav", @"amr", @"caf", @"opus" ] containsObject:ext]) return;   // voice messages
    if (![url.scheme hasPrefix:@"http"] && !url.isFileURL) return;
    @synchronized (self) {
        for (NSDictionary *v in _videos) if ([v[@"url"] isEqual:url]) { [_videos removeObject:v]; break; }
        [_videos insertObject:@{ @"url": url, @"at": NSDate.date } atIndex:0];
        if (_videos.count > 15) [_videos removeLastObject];
    }
}

static NSInteger PVQualityScore(NSURL *u) {
    NSString *s = u.absoluteString.lowercaseString;
    NSInteger q = 0;
    if (u.isFileURL) q += 6;
    if ([s containsString:@"2160"] || [s containsString:@"4k"]) q += 8;
    if ([s containsString:@"1440"]) q += 7;
    if ([s containsString:@"1080"] || [s containsString:@"fhd"]) q += 6;
    if ([s containsString:@"720"]) q += 3;
    if ([s containsString:@"hd"]) q += 2;
    if ([s containsString:@"480"]) q -= 1;
    if ([s containsString:@"360"] || [s containsString:@"240"]) q -= 3;
    if ([s containsString:@".m3u8"]) q -= 20;
    return q;
}

static NSArray<NSURL *> *PVURLsOfItem(id item) {
    NSMutableArray *out = [NSMutableArray array];
    id urls = nil;
    @try { urls = [item valueForKey:@"mediaURLs"]; } @catch (NSException *e) {}
    if (![urls isKindOfClass:NSArray.class]) return out;
    for (id u in (NSArray *)urls) {
        id v = u;
        if (![v isKindOfClass:NSURL.class] && ![v isKindOfClass:NSString.class])
            for (NSString *k in @[ @"url", @"URL", @"mediaURL", @"urlString", @"link" ]) {
                @try { id x = [u valueForKey:k]; if (x) { v = x; break; } } @catch (NSException *e) {}
            }
        NSURL *url = [v isKindOfClass:NSURL.class] ? v : ([v isKindOfClass:NSString.class] ? ([v hasPrefix:@"/"] ? [NSURL fileURLWithPath:v] : [NSURL URLWithString:v]) : nil);
        if (url) [out addObject:url];
    }
    return out;
}

static NSURL *PVBestURL(NSArray<NSURL *> *urls) {
    NSURL *best = nil; NSInteger score = NSIntegerMin;
    for (NSURL *u in urls) { NSInteger s = PVQualityScore(u); if (s > score) { score = s; best = u; } }
    return best;
}

- (void)noteVideoItem:(id)item {
    NSURL *best = PVBestURL(PVURLsOfItem(item));
    if (best) [self noteVideoURL:best];
}

- (NSArray *)recentVideos { @synchronized (self) { return [_videos copy]; } }

- (void)saveVideo:(NSURL *)url { [self saveVideo:url from:nil]; }

- (void)saveVideo:(NSURL *)url from:(UIButton *)button {
    if ([url.pathExtension.lowercaseString isEqualToString:@"m3u8"]) { [self saveHLS:url from:button]; return; }
    PVDownloadStarted(button);
    // Zalo's video CDN keeps each rendition under /<height>/ in the same signed
    // folder: ask for 1080p first, fall back to what was playing.
    if (!url.isFileURL && ![objc_getAssociatedObject(url, &kTriedKey) boolValue]) {
        NSString *s = url.absoluteString;
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"/(240|360|480|540|720)/" options:0 error:nil];
        NSTextCheckingResult *m1 = [re firstMatchInString:s options:0 range:NSMakeRange(0, s.length)];
        if (m1 && [url.host hasSuffix:@"zadn.vn"]) {
            NSURL *hd = [NSURL URLWithString:[s stringByReplacingCharactersInRange:m1.range withString:@"/1080/"]];
            NSMutableURLRequest *head = [NSMutableURLRequest requestWithURL:hd];
            head.HTTPMethod = @"HEAD"; head.timeoutInterval = 8;
            [[NSURLSession.sharedSession dataTaskWithRequest:head completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
                NSInteger code = [(NSHTTPURLResponse *)r statusCode];
                NSURL *pick = (code >= 200 && code < 300) ? hd : url;
                PVLog(@"video: 1080p %@ (HTTP %ld)", pick == hd ? @"available" : @"not available", (long)code);
                objc_setAssociatedObject(pick, &kTriedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [self saveVideo:pick from:button];
            }] resume];
            return;
        }
    }
    void (^toPhotos)(NSURL *) = ^(NSURL *file) {
        [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelReadWrite handler:^(PHAuthorizationStatus st) {
            if (st != PHAuthorizationStatusAuthorized && st != PHAuthorizationStatusLimited) {
                PVDownloadFinished(button, NO, @"Hãy cho Zalo quyền truy cập Ảnh trong Cài đặt");
                return;
            }
            [PHPhotoLibrary.sharedPhotoLibrary performChanges:^{
                [PHAssetChangeRequest creationRequestForAssetFromVideoAtFileURL:file];
            } completionHandler:^(BOOL ok, NSError *e) {
                if (!ok) PVLog(@"video: save failed %@", e);
                if (![file isEqual:url]) [NSFileManager.defaultManager removeItemAtURL:file error:nil];
                PVDownloadFinished(button, ok, ok ? @"Đã lưu video vào Ảnh" : @"Không lưu được video này");
            }];
        }];
    };
    if (url.isFileURL) {
        if ([@[ @"mp4", @"mov", @"m4v" ] containsObject:url.pathExtension.lowercaseString]) { toPhotos(url); return; }
        NSURL *dst = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:[NSString stringWithFormat:@"ZaloPV-%@.mp4", NSUUID.UUID.UUIDString]];
        NSError *e = nil;
        if (![NSFileManager.defaultManager copyItemAtURL:url toURL:dst error:&e]) { PVLog(@"video: copy failed %@", e); PVDownloadFinished(button, NO, @"Không đọc được tệp video"); return; }
        toPhotos(dst);
        return;
    }
    [[NSURLSession.sharedSession downloadTaskWithURL:url completionHandler:^(NSURL *tmp, NSURLResponse *resp, NSError *err) {
        NSString *type = [(NSHTTPURLResponse *)resp MIMEType] ?: @"";
        if (!tmp || err || [type containsString:@"mpegurl"] || [type hasPrefix:@"text/"]) {
            PVLog(@"video: download failed %@ %@", err, type);
            PVDownloadFinished(button, NO, @"Không tải được video này");
            return;
        }
        NSString *ext = [type containsString:@"quicktime"] ? @"mov" : @"mp4";
        NSURL *dst = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:
                      [NSString stringWithFormat:@"ZaloPV-%@.%@", NSUUID.UUID.UUIDString, ext]];
        [NSFileManager.defaultManager moveItemAtURL:tmp toURL:dst error:nil];
        toPhotos(dst);
    }] resume];
}
@end



#pragma mark - HLS (Zalo Video streams)

static NSData *PVFetchSync(NSURL *u, NSInteger *status) {
    __block NSData *out = nil; __block NSInteger code = 0;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:u];
    r.timeoutInterval = 30;
    [[NSURLSession.sharedSession dataTaskWithRequest:r completionHandler:^(NSData *d, NSURLResponse *resp, NSError *e) {
        code = [(NSHTTPURLResponse *)resp statusCode];
        if (!e && code >= 200 && code < 300) out = d;
        dispatch_semaphore_signal(sem);
    }] resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC));
    if (status) *status = code;
    return out;
}
static NSString *PVAttr(NSString *line, NSString *name) {
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:[NSString stringWithFormat:@"%@=(\"([^\"]*)\"|([^,]*))", name] options:0 error:nil];
    NSTextCheckingResult *m = [re firstMatchInString:line options:0 range:NSMakeRange(0, line.length)];
    if (!m) return nil;
    NSRange r = [m rangeAtIndex:2].location != NSNotFound ? [m rangeAtIndex:2] : [m rangeAtIndex:3];
    return [line substringWithRange:r];
}
static NSData *PVAESDecrypt(NSData *d, NSData *key, NSData *iv) {
    NSMutableData *out = [NSMutableData dataWithLength:d.length + kCCBlockSizeAES128];
    size_t moved = 0;
    CCCryptorStatus st = CCCrypt(kCCDecrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding, key.bytes, key.length, iv.bytes, d.bytes, d.length, out.mutableBytes, out.length, &moved);
    if (st != kCCSuccess) return nil;
    out.length = moved;
    return out;
}

@implementation PVMedia (HLS)
- (void)saveHLS:(NSURL *)url from:(UIButton *)button {
    PVDownloadStarted(button);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSURL *list = url;
        NSInteger code = 0;
        // Same folder layout as the feed CDN: try the 1080p rendition first.
        NSString *s = url.absoluteString;
        NSRange r720 = [s rangeOfString:@"/720/"];
        NSData *text = nil;
        if (r720.location != NSNotFound) {
            NSURL *hd = [NSURL URLWithString:[s stringByReplacingCharactersInRange:r720 withString:@"/1080/"]];
            text = PVFetchSync(hd, &code);
            if (text) list = hd;
            PVLog(@"zch: 1080p %@ (HTTP %ld)", text ? @"available" : @"not available", (long)code);
        }
        if (!text) text = PVFetchSync(list, &code);
        NSString *body = text ? [[NSString alloc] initWithData:text encoding:NSUTF8StringEncoding] : nil;
        if (![body hasPrefix:@"#EXTM3U"]) { PVLog(@"zch: playlist failed HTTP %ld", (long)code); PVDownloadFinished(button, NO, @"Không tải được danh sách video"); return; }
        // Master playlist: pick the highest-bandwidth variant.
        if ([body containsString:@"#EXT-X-STREAM-INF"]) {
            NSArray *lines = [body componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
            long best = -1; NSURL *pick = nil;
            for (NSUInteger i = 0; i + 1 < lines.count; i++) {
                if (![lines[i] hasPrefix:@"#EXT-X-STREAM-INF"]) continue;
                long bw = [PVAttr(lines[i], @"BANDWIDTH") longLongValue];
                NSString *next = [lines[i + 1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                if (bw > best && next.length && ![next hasPrefix:@"#"]) { best = bw; pick = [NSURL URLWithString:next relativeToURL:list].absoluteURL; }
            }
            if (!pick) { PVDownloadFinished(button, NO, @"Không đọc được video"); return; }
            list = pick;
            text = PVFetchSync(list, &code);
            body = text ? [[NSString alloc] initWithData:text encoding:NSUTF8StringEncoding] : nil;
            if (![body hasPrefix:@"#EXTM3U"]) { PVDownloadFinished(button, NO, @"Không tải được video"); return; }
        }
        NSMutableArray<NSURL *> *segs = [NSMutableArray array];
        NSURL *initURL = nil, *keyURL = nil; NSString *ivHex = nil; long long seq = 0;
        for (NSString *raw in [body componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
            NSString *line = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (!line.length) continue;
            if ([line hasPrefix:@"#EXT-X-MEDIA-SEQUENCE:"]) seq = [[line substringFromIndex:22] longLongValue];
            else if ([line hasPrefix:@"#EXT-X-MAP:"]) { NSString *u = PVAttr(line, @"URI"); if (u) initURL = [NSURL URLWithString:u relativeToURL:list].absoluteURL; }
            else if ([line hasPrefix:@"#EXT-X-KEY:"]) {
                NSString *method = PVAttr(line, @"METHOD");
                if ([method isEqualToString:@"AES-128"]) { NSString *u = PVAttr(line, @"URI"); keyURL = u ? [NSURL URLWithString:u relativeToURL:list].absoluteURL : nil; ivHex = PVAttr(line, @"IV"); }
                else if (method && ![method isEqualToString:@"NONE"]) { PVLog(@"zch: protected stream %@", method); PVDownloadFinished(button, NO, @"Video này được bảo vệ, không tải được"); return; }
            } else if (![line hasPrefix:@"#"]) [segs addObject:[NSURL URLWithString:line relativeToURL:list].absoluteURL];
        }
        if (!segs.count) { PVDownloadFinished(button, NO, @"Không đọc được video"); return; }
        NSData *key = keyURL ? PVFetchSync(keyURL, NULL) : nil;
        if (keyURL && key.length != 16) { PVDownloadFinished(button, NO, @"Không lấy được khoá video"); return; }
        BOOL fmp4 = initURL != nil || [@[ @"m4s", @"mp4" ] containsObject:segs.firstObject.pathExtension.lowercaseString];
        NSURL *dst = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:[NSString stringWithFormat:@"ZaloVideo-%@.%@", NSUUID.UUID.UUIDString, fmp4 ? @"mp4" : @"ts"]];
        [NSFileManager.defaultManager createFileAtPath:dst.path contents:nil attributes:nil];
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingToURL:dst error:nil];
        if (initURL) { NSData *d = PVFetchSync(initURL, NULL); if (!d) { PVDownloadFinished(button, NO, @"Không tải được video"); return; } [fh writeData:d]; }
        PVLog(@"zch: downloading %lu parts (%@%@)", (unsigned long)segs.count, fmp4 ? @"fMP4" : @"TS", key ? @", AES" : @"");
        for (NSUInteger i = 0; i < segs.count; i++) {
            NSData *d = nil;
            for (int tryN = 0; tryN < 3 && !d; tryN++) d = PVFetchSync(segs[i], NULL);
            if (!d) { [fh closeFile]; [NSFileManager.defaultManager removeItemAtURL:dst error:nil]; PVDownloadFinished(button, NO, @"Mạng yếu, tải video bị gián đoạn"); return; }
            if (key) {
                NSMutableData *iv = [NSMutableData dataWithLength:16];
                if (ivHex.length >= 34) {
                    NSString *hex = [ivHex substringFromIndex:2];
                    for (int b = 0; b < 16; b++) { unsigned v = 0; sscanf(hex.UTF8String + b * 2, "%2x", &v); ((uint8_t *)iv.mutableBytes)[b] = (uint8_t)v; }
                } else { uint64_t n = CFSwapInt64HostToBig((uint64_t)(seq + (long long)i)); memcpy((uint8_t *)iv.mutableBytes + 8, &n, 8); }
                d = PVAESDecrypt(d, key, iv);
                if (!d) { [fh closeFile]; PVDownloadFinished(button, NO, @"Không giải mã được video"); return; }
            }
            [fh writeData:d];
        }
        [fh closeFile];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (fmp4) { [self saveVideo:dst from:button]; return; }
            // MPEG-TS cannot go into Photos; offer it as a file (VLC, Files...).
            PVDownloadFinished(button, YES, @"Đã tải xong, chọn nơi lưu video");
            PVPresentDetached([[UIActivityViewController alloc] initWithActivityItems:@[ dst ] applicationActivities:nil], nil);
        });
    });
}
@end

#pragma mark - Download button on viewers

static id PVKVm(id o, NSString *k) {
    if (!o || !k.length) return nil;
    @try { return [o valueForKeyPath:k]; } @catch (NSException *e) { return nil; }
}

static NSURL *PVURLFrom(id v) {
    if ([v isKindOfClass:NSURL.class]) return v;
    if (![v isKindOfClass:NSString.class] || ![v length]) return nil;
    NSString *s = v;
    if ([s hasPrefix:@"/"]) return [NSURL fileURLWithPath:s];
    NSURL *u = [NSURL URLWithString:s];
    return u.scheme ? u : nil;
}

/// The page on screen in a full-screen viewer: the one under the middle of the pager.
static UIView *PVCurrentPage(UIViewController *viewer) {
    id centre = PVKVm(viewer, @"centerPage");
    if ([centre isKindOfClass:UIView.class]) return centre;
    UIScrollView *pager = PVKVm(viewer, @"photoAlbumView");
    if (![pager isKindOfClass:UIScrollView.class]) return nil;
    CGPoint mid = CGPointMake(pager.contentOffset.x + pager.bounds.size.width / 2, pager.contentOffset.y + pager.bounds.size.height / 2);
    for (UIView *v in pager.subviews) if (!v.hidden && CGRectContainsPoint(v.frame, mid)) return v;
    return nil;
}

/// {video or photo URL} for the page's object, best quality first.
static NSDictionary *PVMediaOf(UIView *page) {
    NSMutableArray *objects = [NSMutableArray array];
    for (NSString *k in @[ @"pageObject", @"currentPageObject", @"pageController.currentPageObject", @"controller.currentPageObject", @"videoController.playbackItem", @"object" ]) {
        id o = PVKVm(page, k); if (o) [objects addObject:o];
    }
    NSArray *videoKeys = @[ @"localHDPlaybackURL", @"videoItem.localHDPlaybackURL", @"localPlaybackURL", @"MP4PlaybackURL", @"mediaItemSrcVideo",
                            @"story.videoItem.localHDPlaybackURL", @"story.videoItem.localPlaybackURL", @"story.videoItem.MP4PlaybackURL",
                            @"videoItem.localPlaybackURL", @"videoItem.MP4PlaybackURL", @"HLSPlaybackURL", @"story.videoItem.HLSPlaybackURL" ];
    NSArray *photoKeys = @[ @"localHDImageURL", @"remoteHDImageURL", @"assetHDImageURL", @"localFullImageURL", @"story.photoUrl", @"imageURL", @"photoUrl", @"object.imageURL" ];
    for (id o in objects) for (NSString *k in videoKeys) { NSURL *u = PVURLFrom(PVKVm(o, k)); if (u) return @{ @"video": u }; }
    for (id o in objects) for (NSString *k in photoKeys) { NSURL *u = PVURLFrom(PVKVm(o, k)); if (u) return @{ @"photo": u }; }
    return nil;
}

@interface PVDownloadButton : UIButton
@property (nonatomic, weak) UIViewController *viewer;
@end
@implementation PVDownloadButton
@end

static char kDLKey;

@implementation PVMedia (Viewer)
- (void)attachDownloadButtonTo:(UIViewController *)viewer {
    if (!viewer.viewIfLoaded.window) return;
    PVDownloadButton *b = objc_getAssociatedObject(viewer, &kDLKey);
    if (!b) {
        b = (PVDownloadButton *)PVMakeDownloadButton(PVDownloadButton.class);
        b.viewer = viewer;
        [b addTarget:self action:@selector(downloadTapped:) forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(viewer, &kDLKey, b, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView *host = viewer.view;
    if (b.superview != host) [host addSubview:b];
    b.center = PVDownloadSpot(host);
    if (host.subviews.lastObject != b) [host bringSubviewToFront:b];
}

- (void)downloadTapped:(PVDownloadButton *)b {
    UIViewController *viewer = b.viewer;
    UIView *page = PVCurrentPage(viewer);
    NSDictionary *media = PVMediaOf(page);
    if (!media) {
        // Nhật ký video viewer: the post's own video file.
        NSURL *u = PVURLFrom(PVKVm(viewer, @"feedItem.firstVideoMedia.mediaItemSrcVideo"))
                ?: PVURLFrom(PVKVm(viewer, @"fullView.videoURL")) ?: PVURLFrom(PVKVm(viewer, @"containerView.videoURL"));
        if (!u) { id item = PVKVm(viewer, @"playerView.player.contentVideo"); if (item) u = PVBestURL(PVURLsOfItem(item)); }
        if (u) media = @{ @"video": u };
    }
    PVLog(@"download: viewer=%@ page=%@ media=%@", NSStringFromClass(viewer.class), NSStringFromClass(page.class), media);
    if (media[@"video"]) { [self saveVideo:media[@"video"] from:b]; return; }
    if (media[@"photo"]) { [self savePhoto:media[@"photo"] from:b]; return; }
    // Fall back to Zalo's own savers (Zalo shows its own progress then).
    if ([viewer respondsToSelector:NSSelectorFromString(@"saveVideo")]) {
        ((void (*)(id, SEL))objc_msgSend)(viewer, NSSelectorFromString(@"saveVideo"));
        return;
    }
    if ([page respondsToSelector:NSSelectorFromString(@"saveStoryToCameraRoll")]) {
        ((void (*)(id, SEL))objc_msgSend)(page, NSSelectorFromString(@"saveStoryToCameraRoll"));
        return;
    }
    NSDictionary *recent = self.recentVideos.firstObject;
    if (recent && [recent[@"at"] timeIntervalSinceNow] > -120) { [self saveVideo:recent[@"url"] from:b]; return; }
    PVDownloadFinished(b, NO, @"Chưa lấy được ảnh/video này, đợi tải xong rồi bấm lại");
}


- (void)notePlayer:(id)player item:(id)item {
    id view = nil;
    @try { view = [player valueForKey:@"view"]; } @catch (NSException *e) {}
    if ([view isKindOfClass:UIView.class]) objc_setAssociatedObject(view, &kItemKey2, item, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static id PVFindItemIn(UIView *v, int depth) {
    id item = objc_getAssociatedObject(v, &kItemKey2);
    if (item) return item;
    if (depth > 8) return nil;
    for (UIView *s in v.subviews) { id i = PVFindItemIn(s, depth + 1); if (i) return i; }
    return nil;
}

/// Zalo's own engines (ZFFMoviePlayer / ZAVMediaPlayer) about to play.
- (void)notePlayback:(id)player {
    NSMutableArray *urls = [NSMutableArray array];
    id item = PVKVm(player, @"contentVideo");
    if (item) [urls addObjectsFromArray:PVURLsOfItem(item)];
    NSURL *u = PVURLFrom(PVKVm(player, @"contentURL"));
    if (u) [urls addObject:u];
    id asset = PVKVm(player, @"asset") ?: PVKVm(player, @"player.currentItem.asset");
    if ([asset isKindOfClass:AVURLAsset.class]) [urls addObject:((AVURLAsset *)asset).URL];
    NSURL *best = PVBestURL(urls);
    if (!best) return;
    [self noteVideoURL:best];
    id view = PVKVm(player, @"view");
    if ([view isKindOfClass:UIView.class]) objc_setAssociatedObject(view, &kItemKey2, best, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)attachDownloadButtonToCell:(UIView *)cell {
    if (!self.allowSave || !cell.window) { [objc_getAssociatedObject(cell, &kCellDLKey) removeFromSuperview]; return; }
    UIButton *b = objc_getAssociatedObject(cell, &kCellDLKey);
    if (!b) {
        b = PVMakeDownloadButton(UIButton.class);
        b.accessibilityLabel = @"Tải video";
        [b addTarget:self action:@selector(cellDownloadTapped:) forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(cell, &kCellDLKey, b, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView *host = [cell respondsToSelector:@selector(contentView)] ? [(UICollectionViewCell *)cell contentView] : cell;
    if (b.superview != host) [host addSubview:b];
    b.center = PVDownloadSpot(host);
    if (host.subviews.lastObject != b) [host bringSubviewToFront:b];
}

static NSURL *PVURLFromPlayerLayers(CALayer *layer, int depth) {
    if ([layer isKindOfClass:AVPlayerLayer.class]) {
        AVAsset *a = ((AVPlayerLayer *)layer).player.currentItem.asset;
        if ([a isKindOfClass:AVURLAsset.class]) return ((AVURLAsset *)a).URL;
    }
    if (depth > 12) return nil;
    for (CALayer *s in layer.sublayers) { NSURL *u = PVURLFromPlayerLayers(s, depth + 1); if (u) return u; }
    return nil;
}


#pragma mark - Zalo Video (ZChannel)

// Zalo Video plays through its own Swift player, not AVPlayer, so its URL never
// passes our AVFoundation hooks. When the player reports "ready"/"first frame",
// look through the objects it hands us for the media URL.
static uintptr_t *gClassPtrs; static unsigned gClassCount;
static int PVCmpPtr(const void *a, const void *b) { uintptr_t x = *(const uintptr_t *)a, y = *(const uintptr_t *)b; return x < y ? -1 : x > y; }
static BOOL PVIsObjCObject(void *p) {
    if (!p || ((uintptr_t)p & 7) || (intptr_t)p < 0 || malloc_size(p) < 16) return NO;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class *list = objc_copyClassList(&gClassCount);
        gClassPtrs = malloc(sizeof(uintptr_t) * (gClassCount + 1));
        for (unsigned i = 0; i < gClassCount; i++) gClassPtrs[i] = (uintptr_t)(__bridge void *)list[i];
        free(list);
        qsort(gClassPtrs, gClassCount, sizeof(uintptr_t), PVCmpPtr);
    });
    uintptr_t c = (uintptr_t)(__bridge void *)object_getClass((__bridge id)p);
    return c && bsearch(&c, gClassPtrs, gClassCount, sizeof(uintptr_t), PVCmpPtr) != NULL;
}
static NSURL *PVHTTP(id v) {
    NSURL *u = nil;
    if ([v isKindOfClass:NSURL.class]) u = v;
    else if ([v isKindOfClass:NSString.class] && [(NSString *)v hasPrefix:@"http"]) u = [NSURL URLWithString:v];
    if (![u.scheme hasPrefix:@"http"]) return nil;
    NSString *ext = u.pathExtension.lowercaseString;
    if ([@[ @"jpg", @"jpeg", @"png", @"webp", @"gif", @"json", @"js", @"css", @"html" ] containsObject:ext]) return nil;
    return u;
}
static NSURL *PVScanForURL(id o, int depth, NSMutableSet *seen) {
    if (!o || depth > 3) return nil;
    NSValue *key = [NSValue valueWithPointer:(__bridge void *)o];
    if ([seen containsObject:key]) return nil;
    [seen addObject:key];
    NSURL *u = PVHTTP(o); if (u) return u;
    if ([o isKindOfClass:NSString.class] || [o isKindOfClass:NSNumber.class] || [o isKindOfClass:NSData.class] ||
        [o isKindOfClass:UIView.class] || [o isKindOfClass:UIViewController.class] || [o isKindOfClass:UIImage.class] || [o isKindOfClass:CALayer.class]) return nil;
    if ([o isKindOfClass:NSNotification.class]) {
        NSNotification *n = o;
        return PVScanForURL(n.object, depth + 1, seen) ?: PVScanForURL(n.userInfo, depth + 1, seen);
    }
    if ([o isKindOfClass:NSArray.class] || [o isKindOfClass:NSSet.class]) {
        int i = 0;
        for (id x in o) { if (i++ > 12) break; u = PVScanForURL(x, depth + 1, seen); if (u) return u; }
        return nil;
    }
    if ([o isKindOfClass:NSDictionary.class]) {
        int i = 0;
        for (id k in o) { if (i++ > 40) break; u = PVScanForURL([(NSDictionary *)o objectForKey:k], depth + 1, seen); if (u) return u; }
        return nil;
    }
    if ([o isKindOfClass:AVPlayer.class]) o = ((AVPlayer *)o).currentItem;
    if ([o isKindOfClass:AVPlayerItem.class]) o = ((AVPlayerItem *)o).asset;
    if ([o isKindOfClass:AVURLAsset.class]) return PVHTTP(((AVURLAsset *)o).URL);
    for (NSString *k in @[ @"contentURL", @"url", @"URL", @"assetURL", @"currentURL", @"playURL", @"playingURL", @"mediaURL", @"sourceURL", @"dataSource", @"source", @"currentItem", @"playerItem", @"item", @"asset" ]) {
        SEL s = NSSelectorFromString(k);
        if (![o respondsToSelector:s]) continue;
        Method mt = class_getInstanceMethod(object_getClass(o), s);
        char rt[8] = {0}; if (mt) method_getReturnType(mt, rt, sizeof rt);
        if (rt[0] != '@') continue;
        id v = ((id (*)(id, SEL))objc_msgSend)(o, s);
        u = PVScanForURL(v, depth + 1, seen); if (u) return u;
    }
    for (Class c = object_getClass(o); c && c != NSObject.class; c = class_getSuperclass(c)) {
        const char *cn = class_getName(c);
        if (!strncmp(cn, "NS", 2) || !strncmp(cn, "UI", 2) || !strncmp(cn, "CA", 2) || !strncmp(cn, "_NS", 3)) break;
        unsigned n = 0; Ivar *iv = class_copyIvarList(c, &n);
        for (unsigned i = 0; i < n && !u; i++) {
            const char *t = ivar_getTypeEncoding(iv[i]);
            void *p = NULL;
            if (t && t[0] == '@') p = (__bridge void *)object_getIvar(o, iv[i]);
            else if (!t || !t[0]) {   // Swift stored property: a class reference keeps the object pointer in its first word
                p = *(void **)((uint8_t *)(__bridge void *)o + ivar_getOffset(iv[i]));
                if (!PVIsObjCObject(p)) p = NULL;
            }
            if (p) u = PVScanForURL((__bridge id)p, depth + 1, seen);
        }
        free(iv);
        if (u) return u;
    }
    return nil;
}


// --- Reading Swift stored properties (Zalo Video's models are Swift) ---
static BOOL PVReadable(const void *p, size_t n) {
    if (!p || (intptr_t)p < 0x100000000LL) return NO;
    size_t sz = malloc_size(p);
    return sz >= n;
}
// A Swift String is two words. Long native strings keep their UTF-8 bytes 32
// bytes into a heap object; bridged ones hold an NSString.
static NSString *PVSwiftString(const uint8_t *at) {
    uint64_t count = ((const uint64_t *)at)[0], obj = ((const uint64_t *)at)[1];
    if (obj & (1ULL << 61)) return nil;                 // small (≤15 bytes): never a URL
    uint64_t ptr = obj & 0x0FFFFFFFFFFFFFFFULL;
    if (!ptr) return nil;
    if (obj & (1ULL << 62)) {                           // bridged NSString
        return PVIsObjCObject((void *)ptr) && [(__bridge id)(void *)ptr isKindOfClass:NSString.class] ? (__bridge NSString *)(void *)ptr : nil;
    }
    uint64_t len = count & 0x0000FFFFFFFFFFFFULL;
    if (len < 12 || len > 4096 || !PVReadable((void *)ptr, (size_t)len + 32)) return nil;
    NSString *s = [[NSString alloc] initWithBytes:(const void *)(ptr + 32) length:(NSUInteger)len encoding:NSUTF8StringEncoding];
    return [s hasPrefix:@"http"] ? s : nil;
}
static void PVSwiftCollect(void *obj, int depth, NSMutableArray<NSURL *> *out, NSMutableSet *seen) {
    if (!obj || depth > 3 || out.count > 20 || !PVIsObjCObject(obj)) return;
    NSValue *k = [NSValue valueWithPointer:obj];
    if ([seen containsObject:k]) return;
    [seen addObject:k];
    id o = (__bridge id)obj;
    if ([o isKindOfClass:NSString.class] || [o isKindOfClass:NSURL.class]) { NSURL *u = PVHTTP(o); if (u) [out addObject:u]; return; }
    if ([o isKindOfClass:UIView.class] || [o isKindOfClass:UIViewController.class] || [o isKindOfClass:CALayer.class] || [o isKindOfClass:UIImage.class]) return;
    const char *cn = class_getName(object_getClass(o));
    if (strstr(cn, "ContiguousArrayStorage")) {          // Swift array: count at +16, elements from +32
        size_t n = malloc_size(obj);
        uint64_t cnt = *(uint64_t *)((uint8_t *)obj + 16);
        for (uint64_t i = 0; i < cnt && i < 8 && 32 + (i + 1) * 16 <= n; i++) {
            NSString *s = PVSwiftString((uint8_t *)obj + 32 + i * 16);
            NSURL *u = s ? PVHTTP(s) : nil; if (u) [out addObject:u];
        }
        for (uint64_t i = 0; i < cnt && i < 8 && 32 + (i + 1) * 8 <= n; i++) PVSwiftCollect(*(void **)((uint8_t *)obj + 32 + i * 8), depth + 1, out, seen);
        return;
    }
    for (Class c = object_getClass(o); c && c != NSObject.class; c = class_getSuperclass(c)) {
        const char *name = class_getName(c);
        if (!strncmp(name, "NS", 2) || !strncmp(name, "UI", 2) || !strncmp(name, "_NS", 3)) break;
        unsigned n = 0; Ivar *iv = class_copyIvarList(c, &n);
        size_t size = malloc_size(obj);
        for (unsigned i = 0; i < n; i++) {
            ptrdiff_t off = ivar_getOffset(iv[i]);
            if (off < 8 || (size_t)off + 16 > size) continue;
            uint8_t *at = (uint8_t *)obj + off;
            NSString *s = PVSwiftString(at);
            NSURL *u = s ? PVHTTP(s) : nil;
            if (u) { [out addObject:u]; continue; }
            PVSwiftCollect(*(void **)at, depth + 1, out, seen);
        }
        free(iv);
    }
}
static NSURL *PVIvarObject(id o, const char *name) {
    Ivar v = class_getInstanceVariable(object_getClass(o), name);
    if (!v) return nil;
    void *p = *(void **)((uint8_t *)(__bridge void *)o + ivar_getOffset(v));
    return PVIsObjCObject(p) ? (__bridge id)p : nil;
}
static NSMutableDictionary<NSString *, NSURL *> *gZchPrecache;

- (void)noteZChannelImpl:(id)impl object:(id)obj from:(NSString *)where {
    static NSMutableSet *logged; if (!logged) logged = [NSMutableSet set];
    NSString *cls = obj ? NSStringFromClass([obj class]) : @"-";
    NSURL *u = nil;
    @try {
        NSMutableSet *seen = [NSMutableSet set];
        u = PVScanForURL(obj, 0, seen) ?: PVScanForURL(impl, 0, seen);
    } @catch (NSException *e) { PVLog(@"zch: scan error %@", e.reason); }
    NSString *tag = [NSString stringWithFormat:@"%@|%@|%d", where, cls, u != nil];
    if (![logged containsObject:tag]) { [logged addObject:tag]; PVLog(@"zch: %@ object=%@ url=%@", where, cls, u ? [NSString stringWithFormat:@"%@://%@%@", u.scheme, u.host, u.path] : @"(none)"); }
    if (!u) return;
    @synchronized (self) { _zchURL = u; _zchAt = NSDate.date; }
    [self noteVideoURL:u];
}

- (void)noteZChannelPrecache:(id)url {
    static int n;
    NSURL *u = PVHTTP(url);
    if (!u) return;
    if (n++ < 3) PVLog(@"zch: precache %@://%@%@", u.scheme, u.host, u.path);
    @synchronized (self) {
        if (!gZchPrecache) gZchPrecache = [NSMutableDictionary dictionary];
        for (NSString *part in u.pathComponents) if (part.length >= 8) gZchPrecache[part] = u;
        if (gZchPrecache.count > 600) [gZchPrecache removeAllObjects];
    }
}

/// The URL of the video shown in a Zalo Video cell: read from its ZCHVideo
/// model, or matched against what Zalo pre-loaded by the video's id.
- (NSURL *)zchURLForCell:(UIView *)cell {
    id video = PVIvarObject(cell, "video");
    if (!video) { PVLog(@"zch: cell has no video model"); return nil; }
    NSMutableArray<NSURL *> *found = [NSMutableArray array];
    @try { PVSwiftCollect((__bridge void *)video, 0, found, [NSMutableSet set]); } @catch (NSException *e) {}
    NSMutableArray *media = [NSMutableArray array];
    for (NSURL *u in found) {
        NSString *ext = u.pathExtension.lowercaseString;
        if ([@[ @"m3u8", @"mp4", @"mov", @"m4v" ] containsObject:ext]) [media addObject:u];
    }
    NSString *vid = nil, *enc = nil;
    @try { vid = [video valueForKey:@"id"]; enc = [video valueForKey:@"encodedId"]; } @catch (NSException *e) {}
    PVLog(@"zch: cell video id=%@ enc=%@ urls=%lu media=%lu", vid ?: @"-", enc ?: @"-", (unsigned long)found.count, (unsigned long)media.count);
    for (NSURL *u in media) PVLog(@"zch:   %@://%@%@", u.scheme, u.host, u.path);
    NSURL *best = nil;
    for (NSURL *u in media) if ([u.pathExtension.lowercaseString isEqualToString:@"mp4"]) best = best ?: u;
    if (!best) best = PVBestURL(media);
    if (best) return best;
    @synchronized (self) {
        for (NSString *key in @[ enc ?: @"", vid ?: @"" ]) if ([key isKindOfClass:NSString.class] && key.length && gZchPrecache[key]) return gZchPrecache[key];
    }
    return nil;
}

- (void)cellDownloadTapped:(UIButton *)b {
    UIView *cell = b.superview;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class] && ![cell isKindOfClass:UITableViewCell.class]) cell = cell.superview;
    id item = PVFindItemIn(cell ?: b.superview, 0);
    NSURL *u = [item isKindOfClass:NSURL.class] ? item : (item ? PVBestURL(PVURLsOfItem(item)) : nil);
    if (!u) u = PVURLFromPlayerLayers((cell ?: b.superview).layer, 0);
    if (!u && cell) u = [self zchURLForCell:cell];
    if (!u) @synchronized (self) { if (_zchURL && [_zchAt timeIntervalSinceNow] > -900) u = _zchURL; }
    PVLog(@"download: Zalo Video cell item=%@ url=%@", item ? NSStringFromClass([item class]) : @"-", u);
    if (!u) {
        NSDictionary *recent = self.recentVideos.firstObject;
        if (recent && [recent[@"at"] timeIntervalSinceNow] > -120) u = recent[@"url"];
    }
    if (u) [self saveVideo:u from:b]; else PVDownloadFinished(b, NO, @"Chưa lấy được video này. Bấm Gửi nhật ký lỗi trong menu Zalỏ Business để báo lại");
}

- (void)savePhoto:(NSURL *)url { [self savePhoto:url from:nil]; }

- (void)savePhoto:(NSURL *)url from:(UIButton *)button {
    PVDownloadStarted(button);
    void (^save)(NSData *) = ^(NSData *data) {
        UIImage *img = data ? [UIImage imageWithData:data] : nil;
        if (!img) { PVDownloadFinished(button, NO, @"Không tải được ảnh này"); return; }
        [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelReadWrite handler:^(PHAuthorizationStatus st) {
            if (st != PHAuthorizationStatusAuthorized && st != PHAuthorizationStatusLimited) {
                PVDownloadFinished(button, NO, @"Hãy cho Zalo quyền truy cập Ảnh trong Cài đặt");
                return;
            }
            [PHPhotoLibrary.sharedPhotoLibrary performChanges:^{
                PHAssetCreationRequest *r = [PHAssetCreationRequest creationRequestForAsset];
                [r addResourceWithType:PHAssetResourceTypePhoto data:data options:nil];
            } completionHandler:^(BOOL ok, NSError *e) {
                PVDownloadFinished(button, ok, ok ? @"Đã lưu ảnh vào Ảnh" : @"Không lưu được ảnh");
            }];
        }];
    };
    if (url.isFileURL) { save([NSData dataWithContentsOfURL:url]); return; }
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) { save(d); }] resume];
}
@end

#pragma mark - Screen

@interface PVVideosController : UITableViewController
@end
@implementation PVVideosController { NSArray *_items; }
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Tải video & Story"; self.view.tintColor = PVBizOrange(); }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; _items = PVMedia.shared.recentVideos; [self.tableView reloadData]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return s == 0 ? 4 : MAX(1, (NSInteger)_items.count); }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return s == 0 ? @"Story, ảnh, video Nhật ký" : @"Video vừa xem trong Zalo"; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) return @"Gửi nguyên độ phân giải: ảnh và video gửi đi ở chất lượng gốc (Zalo vẫn có thể giới hạn dung lượng hoặc độ dài video). Khi xem Story, ảnh hay video toàn màn hình sẽ có nút ⬇︎ để tải về Ảnh. Xem Story ẩn danh: người đăng không thấy bạn trong danh sách đã xem (bật trước khi mở Story; lượt xem đã gửi trước đó không gỡ được).";
    return @"Cách khác: mở video ở Nhật ký, Khám phá, Story hoặc trong chat cho chạy vài giây, rồi vào đây chạm vào video mới nhất để lưu vào Ảnh.";
}
- (void)safariToggled:(UISwitch *)sw { [NSUserDefaults.standardUserDefaults setBool:sw.on forKey:PVLinkKeySafari]; }
- (void)originalToggled:(UISwitch *)sw { [NSUserDefaults.standardUserDefaults setBool:sw.on forKey:PVMediaKeyOriginal]; }
- (void)anonToggled:(UISwitch *)sw { [NSUserDefaults.standardUserDefaults setBool:sw.on forKey:PVStoryKeyAnon]; }
- (void)saveToggled:(UISwitch *)sw { [NSUserDefaults.standardUserDefaults setBool:sw.on forKey:PVMediaKeySave]; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    c.textLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    c.detailTextLabel.font = [UIFont systemFontOfSize:14];
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    c.imageView.tintColor = PVBizOrange();
    if (ip.section == 0 && ip.row == 3) {
        c.textLabel.text = @"Mở link bằng Safari";
        c.detailTextLabel.text = @"Link web ngoài mở ra Safari, trang của Zalo vẫn mở trong app";
        c.imageView.image = [UIImage systemImageNamed:@"safari.fill"];
        UISwitch *sw = [UISwitch new]; sw.onTintColor = PVBizOrange();
        sw.on = PVMedia.shared.linksInSafari;
        [sw addTarget:self action:@selector(safariToggled:) forControlEvents:UIControlEventValueChanged];
        c.accessoryView = sw; c.selectionStyle = UITableViewCellSelectionStyleNone;
        return c;
    }
    if (ip.section == 0 && ip.row == 2) {
        c.textLabel.text = @"Gửi ảnh, video nguyên độ phân giải";
        c.detailTextLabel.text = @"Không để Zalo nén khi gửi";
        c.imageView.image = [UIImage systemImageNamed:@"photo.badge.checkmark"];
        UISwitch *sw = [UISwitch new]; sw.onTintColor = PVBizOrange();
        sw.on = PVMedia.shared.sendOriginal;
        [sw addTarget:self action:@selector(originalToggled:) forControlEvents:UIControlEventValueChanged];
        c.accessoryView = sw; c.selectionStyle = UITableViewCellSelectionStyleNone;
        return c;
    }
    if (ip.section == 0 && ip.row == 1) {
        c.textLabel.text = @"Xem Story ẩn danh";
        c.imageView.image = [UIImage systemImageNamed:@"eye.slash.fill"];
        UISwitch *sw = [UISwitch new]; sw.onTintColor = PVBizOrange();
        sw.on = PVMedia.shared.anonStory;
        [sw addTarget:self action:@selector(anonToggled:) forControlEvents:UIControlEventValueChanged];
        c.accessoryView = sw; c.selectionStyle = UITableViewCellSelectionStyleNone;
        return c;
    }
    if (ip.section == 0) {
        c.textLabel.text = @"Cho phép lưu Story, ảnh, video";
        c.imageView.image = [UIImage systemImageNamed:@"square.and.arrow.down.fill"];
        UISwitch *sw = [UISwitch new]; sw.onTintColor = PVBizOrange();
        sw.on = PVMedia.shared.allowSave;
        [sw addTarget:self action:@selector(saveToggled:) forControlEvents:UIControlEventValueChanged];
        c.accessoryView = sw; c.selectionStyle = UITableViewCellSelectionStyleNone;
        return c;
    }
    if (!_items.count) {
        c.textLabel.text = @"Chưa có video nào";
        c.detailTextLabel.text = @"Mở một video trong Zalo trước";
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        return c;
    }
    NSDictionary *v = _items[ip.row];
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"HH:mm:ss";
    c.textLabel.text = [NSString stringWithFormat:@"%@Video lúc %@", ip.row == 0 ? @"Mới nhất · " : @"", [f stringFromDate:v[@"at"]]];
    NSURL *u = v[@"url"];
    c.detailTextLabel.text = u.isFileURL ? @"Đã có trên máy" : u.host;
    c.imageView.image = [UIImage systemImageNamed:@"arrow.down.circle.fill"];
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 1 && _items.count) [PVMedia.shared saveVideo:_items[ip.row][@"url"]];
}
@end

