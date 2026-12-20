// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version. See the LICENSE file at the root of this repository.

#import <UIKit/UIKit.h>

extern NSString *const PVAdsKeyBlock;    // BOOL, default YES
extern NSString *const PVMediaKeySave;   // BOOL, default YES
extern NSString *const PVMediaKeyOriginal; // BOOL, default YES: send photos/videos at original resolution
extern NSString *const PVLinkKeySafari;    // BOOL, default YES: open web links in Safari
extern NSString *const PVStoryKeyAnon;   // BOOL, default YES: view Stories without a view receipt

/// Chặn quảng cáo (hides Zalo's ad and promotion views) and
/// Tải video (remembers videos played in Zalo and saves one to Photos).
@interface PVMedia : NSObject
+ (instancetype)shared;
- (void)start;
@property (nonatomic, readonly) BOOL blockAds;
/// Zalo's own "Lưu" for others' Stories and Nhật ký photos/videos.
@property (nonatomic, readonly) BOOL allowSave;
@property (nonatomic, readonly) BOOL anonStory;
@property (nonatomic, readonly) BOOL sendOriginal;
@property (nonatomic, readonly) BOOL linksInSafari;
/// YES when the link is an outside web page (not Zalo/VNG) and was handed to Safari.
- (BOOL)openInSafariIfExternal:(id)urlOrString;
- (BOOL)isAdView:(UIView *)v;
/// A video Zalo is about to play.
- (void)noteVideoURL:(NSURL *)url;
/// A ZVideoItem Zalo's own player is about to play.
- (void)noteVideoItem:(id)item;
/// {url, at} of videos played lately, newest first.
- (NSArray<NSDictionary *> *)recentVideos;
- (void)saveVideo:(NSURL *)url;
+ (UIViewController *)videosController;
@end

@interface PVMedia (Viewer)
/// Round "Tải về" button on Zalo's full-screen viewers (Story, Nhật ký, chat).
- (void)attachDownloadButtonTo:(UIViewController *)viewer;
/// Download button on a full-screen Zalo Video (ZChannel) cell.
- (void)attachDownloadButtonToCell:(UIView *)cell;
- (void)notePlayer:(id)player item:(id)item;
- (void)notePlayback:(id)player;
/// Zalo Video (ZChannel) player events: find the URL of what is playing now.
- (void)noteZChannelImpl:(id)impl object:(id)obj from:(NSString *)where;
- (void)noteZChannelPrecache:(id)url;
@end

/// YES when p points at a live Objective-C or Swift object (its class word is a registered class). Reads no objc state from p before that.
FOUNDATION_EXPORT BOOL PVIsLiveObject(void *p);
