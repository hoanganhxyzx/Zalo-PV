// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version. See the LICENSE file at the root of this repository.

#import "PVMedia.h"
#import "PVBookUI.h"
#import "PVLog.h"
#import <Photos/Photos.h>
#import <objc/runtime.h>
#import <objc/message.h>

NSString *const PVAdsKeyBlock = @"pvads.block";
NSString *const PVMediaKeySave = @"pvmedia.save";
NSString *const PVStoryKeyAnon = @"pvstory.anon";

@implementation PVMedia {
    NSSet<Class> *_adClasses;
    NSMutableArray<NSDictionary *> *_videos;
    BOOL _block, _save, _anon;
}

+ (UIViewController *)videosController { return [NSClassFromString(@"PVVideosController") new]; }

+ (instancetype)shared {
    static PVMedia *m; static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [PVMedia new]; });
    return m;
}

- (void)start {
    [NSUserDefaults.standardUserDefaults registerDefaults:@{ PVAdsKeyBlock: @YES, PVMediaKeySave: @YES, PVStoryKeyAnon: @YES }];
    _videos = [NSMutableArray array];
    _block = [NSUserDefaults.standardUserDefaults boolForKey:PVAdsKeyBlock];
    _save = [NSUserDefaults.standardUserDefaults boolForKey:PVMediaKeySave];
    _anon = [NSUserDefaults.standardUserDefaults boolForKey:PVStoryKeyAnon];
    [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
        self->_block = [NSUserDefaults.standardUserDefaults boolForKey:PVAdsKeyBlock];
        self->_save = [NSUserDefaults.standardUserDefaults boolForKey:PVMediaKeySave];
        self->_anon = [NSUserDefaults.standardUserDefaults boolForKey:PVStoryKeyAnon];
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

- (BOOL)isAdView:(UIView *)v {
    if (!_adClasses.count) return NO;
    for (Class c = object_getClass(v); c && c != UIView.class; c = class_getSuperclass(c))
        if ([_adClasses containsObject:c]) return YES;
    return NO;
}

#pragma mark - Videos

- (void)noteVideoURL:(NSURL *)url {
    if (!url) return;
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

- (void)saveVideo:(NSURL *)url {
    if ([url.pathExtension.lowercaseString isEqualToString:@"m3u8"]) {
        [PVBookUI toast:@"Video này phát trực tuyến từng đoạn, chưa tải về được"];
        return;
    }
    [PVBookUI toast:@"Đang tải video…"];
    void (^toPhotos)(NSURL *) = ^(NSURL *file) {
        [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelReadWrite handler:^(PHAuthorizationStatus st) {
            if (st != PHAuthorizationStatusAuthorized && st != PHAuthorizationStatusLimited) {
                dispatch_async(dispatch_get_main_queue(), ^{ [PVBookUI toast:@"Hãy cho Zalo quyền truy cập Ảnh trong Cài đặt"]; });
                return;
            }
            [PHPhotoLibrary.sharedPhotoLibrary performChanges:^{
                [PHAssetChangeRequest creationRequestForAssetFromVideoAtFileURL:file];
            } completionHandler:^(BOOL ok, NSError *e) {
                if (!ok) PVLog(@"video: save failed %@", e);
                if (![file isEqual:url]) [NSFileManager.defaultManager removeItemAtURL:file error:nil];
                dispatch_async(dispatch_get_main_queue(), ^{ [PVBookUI toast:ok ? @"Đã lưu video vào Ảnh" : @"Không lưu được video này"]; });
            }];
        }];
    };
    if (url.isFileURL) {
        if ([@[ @"mp4", @"mov", @"m4v" ] containsObject:url.pathExtension.lowercaseString]) { toPhotos(url); return; }
        NSURL *dst = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:[NSString stringWithFormat:@"ZaloPV-%@.mp4", NSUUID.UUID.UUIDString]];
        NSError *e = nil;
        if (![NSFileManager.defaultManager copyItemAtURL:url toURL:dst error:&e]) { PVLog(@"video: copy failed %@", e); [PVBookUI toast:@"Không đọc được tệp video"]; return; }
        toPhotos(dst);
        return;
    }
    [[NSURLSession.sharedSession downloadTaskWithURL:url completionHandler:^(NSURL *tmp, NSURLResponse *resp, NSError *err) {
        NSString *type = [(NSHTTPURLResponse *)resp MIMEType] ?: @"";
        if (!tmp || err || [type containsString:@"mpegurl"] || [type hasPrefix:@"text/"]) {
            PVLog(@"video: download failed %@ %@", err, type);
            dispatch_async(dispatch_get_main_queue(), ^{ [PVBookUI toast:@"Không tải được video này"]; });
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
        b = [PVDownloadButton buttonWithType:UIButtonTypeCustom];
        b.viewer = viewer;
        b.frame = CGRectMake(0, 0, 40, 40);
        b.layer.cornerRadius = 20;
        b.backgroundColor = [PVBizOrange() colorWithAlphaComponent:0.92];
        b.tintColor = UIColor.whiteColor;
        [b setImage:[UIImage systemImageNamed:@"arrow.down.to.line" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
        b.accessibilityLabel = @"Tải về";
        b.layer.shadowColor = UIColor.blackColor.CGColor; b.layer.shadowOpacity = 0.2; b.layer.shadowRadius = 4; b.layer.shadowOffset = CGSizeMake(0, 2);
        [b addTarget:self action:@selector(downloadTapped:) forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(viewer, &kDLKey, b, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView *host = viewer.view;
    if (b.superview != host) [host addSubview:b];
    UIEdgeInsets s = host.safeAreaInsets;
    b.center = CGPointMake(host.bounds.size.width - s.right - 32, host.bounds.size.height * 0.62);
    if (host.subviews.lastObject != b) [host bringSubviewToFront:b];
}

- (void)downloadTapped:(PVDownloadButton *)b {
    UIViewController *viewer = b.viewer;
    UIView *page = PVCurrentPage(viewer);
    NSDictionary *media = PVMediaOf(page);
    PVLog(@"download: viewer=%@ page=%@ media=%@", NSStringFromClass(viewer.class), NSStringFromClass(page.class), media);
    // Nhật ký video viewer: Zalo's own downloader.
    if ([viewer respondsToSelector:NSSelectorFromString(@"saveVideo")]) {
        ((void (*)(id, SEL))objc_msgSend)(viewer, NSSelectorFromString(@"saveVideo"));
        [PVBookUI toast:@"Đang tải video vào Ảnh…"];
        return;
    }
    if (!media) {
        id urls = PVKVm(viewer, @"playerView.player.contentVideo");
        if (urls) [self noteVideoItem:urls];
        NSURL *u = PVURLFrom(PVKVm(viewer, @"fullView.videoURL")) ?: PVURLFrom(PVKVm(viewer, @"_containerView.videoURL"));
        if (u) media = @{ @"video": u };
    }
    // A Story: Zalo's own save keeps the best copy (Zalo PV turns it on for everyone).
    if ([page respondsToSelector:NSSelectorFromString(@"saveStoryToCameraRoll")] && !media[@"video"]) {
        ((void (*)(id, SEL))objc_msgSend)(page, NSSelectorFromString(@"saveStoryToCameraRoll"));
        [PVBookUI toast:@"Đang lưu Story vào Ảnh…"];
        return;
    }
    if (media[@"video"]) { [self saveVideo:media[@"video"]]; return; }
    if (media[@"photo"]) { [self savePhoto:media[@"photo"]]; return; }
    NSURL *recent = self.recentVideos.firstObject[@"url"];
    if (recent && [self.recentVideos.firstObject[@"at"] timeIntervalSinceNow] > -120) { [self saveVideo:recent]; return; }
    [PVBookUI toast:@"Chưa lấy được ảnh/video này, đợi tải xong rồi bấm lại"];
}

static char kItemKey2, kCellDLKey;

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

- (void)attachDownloadButtonToCell:(UIView *)cell {
    if (!self.allowSave || !cell.window) { [objc_getAssociatedObject(cell, &kCellDLKey) removeFromSuperview]; return; }
    UIButton *b = objc_getAssociatedObject(cell, &kCellDLKey);
    if (!b) {
        b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(0, 0, 40, 40);
        b.layer.cornerRadius = 20;
        b.backgroundColor = [PVBizOrange() colorWithAlphaComponent:0.9];
        b.tintColor = UIColor.whiteColor;
        [b setImage:[UIImage systemImageNamed:@"arrow.down.to.line" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
        b.accessibilityLabel = @"Tải video";
        [b addTarget:self action:@selector(cellDownloadTapped:) forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(cell, &kCellDLKey, b, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView *host = [cell respondsToSelector:@selector(contentView)] ? [(UICollectionViewCell *)cell contentView] : cell;
    if (b.superview != host) [host addSubview:b];
    UIEdgeInsets s = cell.window.safeAreaInsets;
    // top right, clear of the like/comment column on the right edge
    b.center = CGPointMake(host.bounds.size.width - 32, MAX(s.top, 20) + 76);
    if (host.subviews.lastObject != b) [host bringSubviewToFront:b];
}

- (void)cellDownloadTapped:(UIButton *)b {
    UIView *cell = b.superview;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class] && ![cell isKindOfClass:UITableViewCell.class]) cell = cell.superview;
    id item = PVFindItemIn(cell ?: b.superview, 0);
    NSURL *u = item ? PVBestURL(PVURLsOfItem(item)) : nil;
    PVLog(@"download: Zalo Video cell item=%@ url=%@", item ? NSStringFromClass([item class]) : @"-", u);
    if (!u) {
        NSDictionary *recent = self.recentVideos.firstObject;
        if (recent && [recent[@"at"] timeIntervalSinceNow] > -120) u = recent[@"url"];
    }
    if (u) [self saveVideo:u]; else [PVBookUI toast:@"Chưa lấy được video, cho video chạy vài giây rồi bấm lại"];
}

- (void)savePhoto:(NSURL *)url {
    [PVBookUI toast:@"Đang lưu ảnh…"];
    void (^save)(NSData *) = ^(NSData *data) {
        UIImage *img = data ? [UIImage imageWithData:data] : nil;
        if (!img) { dispatch_async(dispatch_get_main_queue(), ^{ [PVBookUI toast:@"Không tải được ảnh này"]; }); return; }
        [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelReadWrite handler:^(PHAuthorizationStatus st) {
            [PHPhotoLibrary.sharedPhotoLibrary performChanges:^{
                PHAssetCreationRequest *r = [PHAssetCreationRequest creationRequestForAsset];
                [r addResourceWithType:PHAssetResourceTypePhoto data:data options:nil];
            } completionHandler:^(BOOL ok, NSError *e) {
                dispatch_async(dispatch_get_main_queue(), ^{ [PVBookUI toast:ok ? @"Đã lưu ảnh vào Ảnh" : @"Không lưu được ảnh"]; });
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
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return s == 0 ? 2 : MAX(1, (NSInteger)_items.count); }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return s == 0 ? @"Story, ảnh, video Nhật ký" : @"Video vừa xem trong Zalo"; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) return @"Khi xem Story, ảnh hay video toàn màn hình sẽ có nút tròn cam ⬇︎ để tải về Ảnh. Xem Story ẩn danh: người đăng không thấy bạn trong danh sách đã xem (bật trước khi mở Story; lượt xem đã gửi trước đó không gỡ được).";
    return @"Cách khác: mở video ở Nhật ký, Khám phá, Story hoặc trong chat cho chạy vài giây, rồi vào đây chạm vào video mới nhất để lưu vào Ảnh.";
}
- (void)anonToggled:(UISwitch *)sw { [NSUserDefaults.standardUserDefaults setBool:sw.on forKey:PVStoryKeyAnon]; }
- (void)saveToggled:(UISwitch *)sw { [NSUserDefaults.standardUserDefaults setBool:sw.on forKey:PVMediaKeySave]; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    c.textLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    c.detailTextLabel.font = [UIFont systemFontOfSize:14];
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    c.imageView.tintColor = PVBizOrange();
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

