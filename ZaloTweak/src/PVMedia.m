// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version. See the LICENSE file at the root of this repository.

#import "PVMedia.h"
#include <malloc/malloc.h>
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
    b.backgroundColor = UIColor.clearColor;
    b.tintColor = UIColor.whiteColor;
    [b setImage:[UIImage systemImageNamed:@"arrow.down.to.line" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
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
    if ([url.pathExtension.lowercaseString isEqualToString:@"m3u8"]) {
        PVDownloadFinished(button, NO, @"Video phát trực tuyến từng đoạn, chưa tải được");
        return;
    }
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
    if (u && n++ < 3) PVLog(@"zch: precache %@://%@%@", u.scheme, u.host, u.path);
}

- (void)cellDownloadTapped:(UIButton *)b {
    UIView *cell = b.superview;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class] && ![cell isKindOfClass:UITableViewCell.class]) cell = cell.superview;
    id item = PVFindItemIn(cell ?: b.superview, 0);
    NSURL *u = [item isKindOfClass:NSURL.class] ? item : (item ? PVBestURL(PVURLsOfItem(item)) : nil);
    if (!u) u = PVURLFromPlayerLayers((cell ?: b.superview).layer, 0);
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

