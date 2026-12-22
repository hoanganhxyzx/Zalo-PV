// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version. See the LICENSE file at the root of this repository.

#import "PVTile.h"
#import "PVComposer.h"
#import "PVStyle.h"
#import "PVExtras.h"
#import "PVInk.h"
#import "PVUtility.h"
#import "PVBookUI.h"
#import "PVLog.h"
#import "PVGlass.h"
#import <PhotosUI/PhotosUI.h>
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <zlib.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *const kGhost = @"pvx.ghost";
static NSString *const kBlur = @"pvx.blur";
static NSString *const kCallConfirm = @"pvx.callconfirm";
static NSString *const kHideTab = @"pvx.hidetab.%lu";      // 1 Danh bạ, 2 Khám phá, 3 Nhật ký
static NSString *const kAccent = @"pvx.accent";            // "RRGGBB", empty = Zalo's blue
static NSString *const kWall = @"pvx.wall";                // BOOL: wallpaper file present and on
static NSString *const kChatFollows = @"pvx.chatfollows";  // BOOL: chats use the app wallpaper
static NSString *const kWallDim = @"pvx.walldim";          // BOOL, default YES
static NSString *const kAppWall = @"pvx.appwall";          // BOOL: whole-app wallpaper file present and on
static NSString *const kAppWallDim = @"pvx.appwalldim";    // BOOL, default YES
static NSString *const kRestore = @"pvx.restore";          // {stage, group} waiting for the next launch

static NSUserDefaults *PVXD(void) { return NSUserDefaults.standardUserDefaults; }

#pragma mark - Ghost Mode, calls

BOOL PVXGhost(void) { return [PVXD() boolForKey:kGhost]; }
BOOL PVXCallConfirm(void) { return [PVXD() boolForKey:kCallConfirm]; }

void PVXConfirmCall(BOOL video, void (^go)(void)) {
    if (!go) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *top = PVBizTop();
        if (!top) { go(); return; }
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Xác nhận cuộc gọi"
                                                                   message:@"Bạn có chắc muốn thực hiện cuộc gọi này không?"
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];
        [a addAction:[UIAlertAction actionWithTitle:@"Gọi" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { go(); }]];
        [top presentViewController:a animated:YES completion:nil];
    });
}

#pragma mark - App switcher cover

static UIView *gCover;

static void PVXShowCover(void) {
    if (![PVXD() boolForKey:kBlur] || gCover) return;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:UIWindowScene.class]) continue;
        UIWindow *w = nil;
        for (UIWindow *x in ((UIWindowScene *)sc).windows) if (x.isKeyWindow) { w = x; break; }
        w = w ?: ((UIWindowScene *)sc).windows.firstObject;
        if (!w) continue;
        UIVisualEffectView *v = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThickMaterial]];
        v.frame = w.bounds;
        v.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        UIImageView *lock = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"lock.fill"
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:44 weight:UIImageSymbolWeightSemibold]]];
        lock.tintColor = UIColor.secondaryLabelColor;
        lock.center = CGPointMake(CGRectGetMidX(w.bounds), CGRectGetMidY(w.bounds));
        lock.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin |
                                UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
        [v.contentView addSubview:lock];
        [w addSubview:v];
        gCover = v;
        return;
    }
}
static void PVXHideCover(void) { [gCover removeFromSuperview]; gCover = nil; }

#pragma mark - Accent colour

static UIColor *gAccent;          // created once, outside the colour hooks
static __thread int gColorDepth;

BOOL PVXAccentOn(void) { return gAccent != nil; }

static UIColor *PVXHex(NSString *hex) {
    unsigned v = 0;
    if (hex.length != 6 || ![[NSScanner scannerWithString:hex] scanHexInt:&v]) return nil;
    return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0 green:((v >> 8) & 0xFF) / 255.0 blue:(v & 0xFF) / 255.0 alpha:1];
}

/// Zalo's blue (#0068FF and its close variants): little red, mid green, full blue.
UIColor *PVXAccentFor(UIColor *c) {
    if (!gAccent || !c || gColorDepth) return c;
    gColorDepth++;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    UIColor *out = c;
    if ([c getRed:&r green:&g blue:&b alpha:&a] && r < 0.2 && g > 0.3 && g < 0.62 && b > 0.85 && a > 0.05)
        out = a < 0.99 ? [gAccent colorWithAlphaComponent:a] : gAccent;
    gColorDepth--;
    return out;
}

#pragma mark - Tabs

BOOL PVXTabHidden(NSUInteger i) { return i >= 1 && i <= 3 && [PVXD() boolForKey:[NSString stringWithFormat:kHideTab, (unsigned long)i]]; }

// Zalo keeps naming and badging tabs by their original position, so once tabs
// are removed those writes would land on the neighbour. The answer comes from
// the bar that was actually built: the switches in Settings only take effect
// the next time Zalo opens.
static BOOL gTabsFiltered;
static NSArray *gAllTabs, *gShownTabs;
static NSMutableSet<NSString *> *gHiddenTitles;
long long PVXVisibleTabIndex(long long index) {
    if (!gTabsFiltered || index < 0 || index >= (long long)gAllTabs.count) return index;
    NSUInteger at = [gShownTabs indexOfObjectIdenticalTo:gAllTabs[(NSUInteger)index]];
    return at == NSNotFound ? -1 : (long long)at;
}
BOOL PVXDropTabTitle(NSString *title) { return title && [gHiddenTitles containsObject:title.precomposedStringWithCanonicalMapping]; }

NSArray *PVXFilterTabs(NSArray *vcs) {
    // Zalo's bar has five tabs: Tin nhắn, Danh bạ, Khám phá, Nhật ký, Cá nhân.
    if (vcs.count != 5) return vcs;
    if (!(PVXTabHidden(1) || PVXTabHidden(2) || PVXTabHidden(3))) {
        gTabsFiltered = NO;
        gHiddenTitles = nil;
        return vcs;
    }
    NSMutableArray *out = [NSMutableArray array];
    NSArray<NSArray<NSString *> *> *names = @[ @[], @[ @"Danh bạ", @"Contacts" ], @[ @"Khám phá", @"Discovery", @"Discover" ],
                                              @[ @"Nhật ký", @"Tường nhà", @"Timeline" ], @[] ];
    NSMutableSet<NSString *> *titles = [NSMutableSet set];
    [vcs enumerateObjectsUsingBlock:^(UIViewController *vc, NSUInteger i, BOOL *stop) {
        if (!PVXTabHidden(i)) { [out addObject:vc]; return; }
        for (NSString *name in names[i]) [titles addObject:name.precomposedStringWithCanonicalMapping];
        if (vc.tabBarItem.title.length) [titles addObject:vc.tabBarItem.title.precomposedStringWithCanonicalMapping];
    }];
    gHiddenTitles = titles;
    gAllTabs = [vcs copy];
    gShownTabs = [out copy];
    gTabsFiltered = YES;
    PVLog(@"tabs: hidden %lu", (unsigned long)(vcs.count - out.count));
    return out;
}

// A last check on the bar as it is drawn: a tab that carries another tab's name
// gets its own back, and a button shows the name its item holds.
void PVXCheckTabs(UITabBarController *controller) {
    if (!gTabsFiltered) return;
    Class cls = NSClassFromString(@"ZTabbarProcessor");
    id processor = [cls respondsToSelector:NSSelectorFromString(@"sharedInstance")] ? [(id)cls valueForKey:@"sharedInstance"] : nil;
    if (![processor respondsToSelector:NSSelectorFromString(@"tabbarArray")]) return;
    NSMutableDictionary<NSNumber *, NSString *> *own = [NSMutableDictionary dictionary];
    for (id model in (NSArray *)[processor valueForKey:@"tabbarArray"]) {
        if (![model respondsToSelector:NSSelectorFromString(@"getTitle")]) return;
        NSString *title = [model valueForKey:@"title"];   // KVC reaches -getTitle
        if (title.length) own[[model valueForKey:@"tabbarIndex"]] = title.precomposedStringWithCanonicalMapping;
    }
    NSSet *others = [NSSet setWithArray:own.allValues];
    static int fixes;
    for (NSNumber *index in own) {
        long long at = PVXVisibleTabIndex(index.longLongValue);
        if (at < 0 || at >= (long long)gShownTabs.count) continue;
        UITabBarItem *item = ((UIViewController *)gShownTabs[(NSUInteger)at]).tabBarItem;
        NSString *now = item.title.precomposedStringWithCanonicalMapping;
        if (!now.length || [now isEqualToString:own[index]]) continue;
        if (![others containsObject:now] && ![gHiddenTitles containsObject:now]) continue;
        item.title = own[index];
        if (fixes++ < 10) PVLog(@"tabs: name at %lld was %@, now %@", at, now, own[index]);
    }
    for (UIView *button in controller.tabBar.subviews) {
        if (![NSStringFromClass(button.class) isEqualToString:@"_ZDSTabBarButton"]) continue;
        UITabBarItem *item = [button valueForKey:@"barItem"];
        UILabel *label = [button valueForKey:@"titleLabel"];
        if (!item.title.length || [label.text isEqualToString:item.title]) continue;
        if (fixes++ < 10) PVLog(@"tabs: label was %@, item %@", label.text, item.title);
        label.text = item.title;
    }
    static BOOL reported;
    if (!reported && controller.tabBar.items.count) {
        reported = YES;
        PVLog(@"tabs: bar %@", [[controller.tabBar.items valueForKey:@"title"] componentsJoinedByString:@" | "]);
    }
}

#pragma mark - Start

void PVXStart(void) {
    [PVXD() registerDefaults:@{ kChatFollows: @YES, kWallDim: @YES, kAppWallDim: @YES, PVInboxGlassKey: @YES, PVGlassHeaderKey: @YES, PVGlassBubbleKey: @YES, PVComposerGlassKey: @YES, PVInkKey: @YES }];
    gAccent = PVXHex([PVXD() stringForKey:kAccent]);

    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { PVXShowCover(); }];
    [nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) { PVXHideCover(); }];
    if (PVXGhost()) PVLog(@"ghost: on");
}

#pragma mark - Backup: what goes in

/// The path of an enumerated item under the folder being walked. Cut by depth,
/// not by the root's length: the enumerator can answer with /private/var/…
/// for a root given as /var/….
static NSString *PVXRel(NSURL *u, NSDirectoryEnumerator *en) {
    NSArray<NSString *> *parts = u.pathComponents;
    NSUInteger depth = MIN((NSUInteger)en.level, parts.count);
    return [NSString pathWithComponents:[parts subarrayWithRange:NSMakeRange(parts.count - depth, depth)]];
}

static NSURL *PVXHome(void) { return [NSURL fileURLWithPath:NSHomeDirectory() isDirectory:YES]; }
static NSURL *PVXGroup(void) {
    // The compat layer maps Zalo's group to the signer's; this is the real folder.
    return [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:@"group.vn.com.vng.zingalo"];
}

/// Caches, logs and other things Zalo rebuilds by itself stay out of the backup.
static BOOL PVXSkip(NSString *rel) {
    NSString *l = rel.lowercaseString;
    for (NSString *p in @[ @"library/caches", @"library/splashboard", @"library/webkit", @"library/saved application state",
                           @"library/cookies", @"library/httpstorages", @"library/logs", @"documents/logs", @"tmp",
                           @"library/pvrestore", @"documents/pvbackup", @"library/application support/pvappearance", @"library/application support/com.crashlytics",
                           @"library/application support/firebase", @"library/application support/google" ])
        if ([l isEqualToString:p] || [l hasPrefix:[p stringByAppendingString:@"/"]]) return YES;
    return [l hasSuffix:@".lock"] || [l containsString:@"/caches/"] || [l containsString:@"/cache/"];
}

/// Every file to back up: absolute path → path inside the archive.
static NSArray<NSArray *> *PVXCollect(unsigned long long *total) {
    NSMutableArray *out = [NSMutableArray array];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray *roots = [NSMutableArray arrayWithObjects:
        @[ [PVXHome() URLByAppendingPathComponent:@"Documents"], @"Documents" ],
        @[ [PVXHome() URLByAppendingPathComponent:@"Library"], @"Library" ], nil];
    if (PVXGroup()) [roots addObject:@[ PVXGroup(), @"AppGroup" ]];
    for (NSArray *r in roots) {
        NSURL *src = r[0]; NSString *prefix = r[1];
        NSDirectoryEnumerator *en = [fm enumeratorAtURL:src includingPropertiesForKeys:@[ NSURLIsDirectoryKey, NSURLIsSymbolicLinkKey, NSURLFileSizeKey ]
                                                options:0 errorHandler:^BOOL(NSURL *u, NSError *e) { return YES; }];
        for (NSURL *u in en) {
            NSString *rel = PVXRel(u, en);
            NSString *inZip = [prefix stringByAppendingPathComponent:rel];
            NSNumber *dir = nil, *isLink = nil, *size = nil;
            [u getResourceValue:&dir forKey:NSURLIsDirectoryKey error:nil];
            if (PVXSkip(inZip)) { if (dir.boolValue) [en skipDescendants]; continue; }
            [u getResourceValue:&isLink forKey:NSURLIsSymbolicLinkKey error:nil];
            if (dir.boolValue || isLink.boolValue) continue;
            [u getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
            [out addObject:@[ u.path, inZip, size ?: @0 ]];
            if (total) *total += size.unsignedLongLongValue;
        }
    }
    return out;
}

/// Already-compressed media is stored as is (fast); everything else is deflated.
static BOOL PVXStoreOnly(NSString *path) {
    static NSSet *ext;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ ext = [NSSet setWithArray:@[ @"jpg", @"jpeg", @"png", @"heic", @"webp", @"gif", @"mp4", @"mov", @"m4a",
                                                         @"aac", @"opus", @"amr", @"mp3", @"zip", @"rar", @"7z", @"gz", @"pdf", @"ts" ]]; });
    return [ext containsObject:path.pathExtension.lowercaseString];
}

static void W16(uint8_t *p, uint16_t v) { p[0] = v; p[1] = v >> 8; }
static void W32(uint8_t *p, uint32_t v) { p[0] = v; p[1] = v >> 8; p[2] = v >> 16; p[3] = v >> 24; }
static void W64(uint8_t *p, uint64_t v) { W32(p, (uint32_t)v); W32(p + 4, (uint32_t)(v >> 32)); }

/// Writes the backup .zip (zip64) to Documents/PVBackup, reporting progress
/// (bytes read so far, total). `stop` returning YES ends it early. Off the main thread.
static NSURL *PVXMakeBackup(NSString **problem, unsigned long long *bytesOut,
                            void (^progress)(unsigned long long done, unsigned long long total), BOOL (^stop)(void)) {
    NSFileManager *fm = NSFileManager.defaultManager;
    unsigned long long total = 0;
    NSArray *files = PVXCollect(&total);
    if (!files.count) { if (problem) *problem = @"Không tìm thấy dữ liệu để sao lưu"; return nil; }
    NSDateFormatter *df = [NSDateFormatter new]; df.dateFormat = @"yyyyMMdd-HHmm";
    NSString *name = [@"ZaloBackup-" stringByAppendingString:[df stringFromDate:NSDate.date]];
    NSURL *outDir = [[PVXHome() URLByAppendingPathComponent:@"Documents"] URLByAppendingPathComponent:@"PVBackup" isDirectory:YES];
    name = [name stringByAppendingFormat:@"-%@", [NSUUID.UUID.UUIDString substringToIndex:8]];
    [fm createDirectoryAtURL:outDir withIntermediateDirectories:YES attributes:nil error:nil];
    NSURL *zip = [outDir URLByAppendingPathComponent:[name stringByAppendingPathExtension:@"zip"]];
    FILE *o = fopen(zip.path.fileSystemRepresentation, "wb");
    if (!o) { if (problem) *problem = @"Không tạo được tệp sao lưu"; return nil; }

    NSMutableData *central = [NSMutableData data];
    uint64_t count = 0;
    unsigned long long done = 0;
    uint8_t *in = malloc(256 * 1024), *zbuf = malloc(256 * 1024);
    if (!in || !zbuf) {
        free(in); free(zbuf); fclose(o);
        [fm removeItemAtURL:zip error:nil];
        if (problem) *problem = @"Không đủ bộ nhớ để sao lưu";
        return nil;
    }
    BOOL failed = NO, cancelled = NO;
    NSData *manifest = [NSJSONSerialization dataWithJSONObject:@{ @"made": @((long long)NSDate.date.timeIntervalSince1970), @"files": @(files.count),
        @"bytes": @(total), @"zalo": [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"" } options:0 error:nil];
    NSURL *manifestURL = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:@"zalo-backup.json"];
    [manifest writeToURL:manifestURL atomically:YES];
    NSMutableArray *all = [files mutableCopy];
    [all addObject:@[ manifestURL.path, @"zalo-backup.json", @(manifest.length) ]];

    for (NSArray *f in all) {
        if (stop && stop()) { cancelled = YES; break; }
        @autoreleasepool {
            NSString *src = f[0];
            NSData *nameData = [[name stringByAppendingPathComponent:f[1]] dataUsingEncoding:NSUTF8StringEncoding];
            if (!nameData.length || nameData.length > 0xFFFF) continue;
            FILE *i = fopen(src.fileSystemRepresentation, "rb");
            if (!i) continue;                                   // gone or locked: skip that one file
            BOOL store = PVXStoreOnly(src);
            uint64_t offset = (uint64_t)ftello(o);
            uint8_t lh[30] = {0}, x[20] = {0};
            W32(lh, 0x04034b50); W16(lh + 4, 45); W16(lh + 6, 0x0800); W16(lh + 8, store ? 0 : 8);
            W16(lh + 10, 0); W16(lh + 12, 0x21);                // a fixed DOS date (1980-01-01): times are not needed to restore
            W32(lh + 18, 0xFFFFFFFF); W32(lh + 22, 0xFFFFFFFF);
            W16(lh + 26, (uint16_t)nameData.length); W16(lh + 28, 20);
            W16(x, 0x0001); W16(x + 2, 16);
            if (fwrite(lh, 1, 30, o) != 30 || fwrite(nameData.bytes, 1, nameData.length, o) != nameData.length || fwrite(x, 1, 20, o) != 20) { failed = YES; fclose(i); break; }
            uLong crc = crc32(0, Z_NULL, 0);
            uint64_t usize = 0, csize = 0;
            z_stream z = {0};
            if (!store && deflateInit2(&z, 6, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK) { failed = YES; fclose(i); break; }
            for (;;) {
                size_t k = fread(in, 1, 256 * 1024, i);
                if (ferror(i)) { failed = YES; break; }
                int flush = (k < 256 * 1024) ? Z_FINISH : Z_NO_FLUSH;
                crc = crc32(crc, in, (uInt)k);
                usize += k; done += k;
                if (store) {
                    if (k && fwrite(in, 1, k, o) != k) { failed = YES; break; }
                    csize += k;
                } else {
                    z.next_in = in; z.avail_in = (uInt)k;
                    do {
                        z.next_out = zbuf; z.avail_out = 256 * 1024;
                        if (deflate(&z, flush) == Z_STREAM_ERROR) { failed = YES; break; }
                        size_t got = 256 * 1024 - z.avail_out;
                        if (got && fwrite(zbuf, 1, got, o) != got) { failed = YES; break; }
                        csize += got;
                    } while (!failed && z.avail_out == 0);
                }
                if (progress) progress(MIN(done, total), total);
                if (failed || flush == Z_FINISH) break;
                if (stop && stop()) { cancelled = YES; break; }
            }
            if (!store) deflateEnd(&z);
            fclose(i);
            if (failed || cancelled) break;
            uint64_t end = (uint64_t)ftello(o);
            uint8_t c4[4]; W32(c4, (uint32_t)crc);
            uint8_t sz[16]; W64(sz, usize); W64(sz + 8, csize);
            if (fseeko(o, (off_t)(offset + 14), SEEK_SET) != 0 || fwrite(c4, 1, 4, o) != 4 ||
                fseeko(o, (off_t)(offset + 30 + nameData.length + 4), SEEK_SET) != 0 || fwrite(sz, 1, 16, o) != 16 ||
                fseeko(o, (off_t)end, SEEK_SET) != 0) { failed = YES; break; }
            uint8_t ch[46] = {0}, cx[28] = {0};
            W32(ch, 0x02014b50); W16(ch + 4, 0x031E); W16(ch + 6, 45); W16(ch + 8, 0x0800); W16(ch + 10, store ? 0 : 8);
            W16(ch + 12, 0); W16(ch + 14, 0x21); W32(ch + 16, (uint32_t)crc);
            W32(ch + 20, 0xFFFFFFFF); W32(ch + 24, 0xFFFFFFFF);
            W16(ch + 28, (uint16_t)nameData.length); W16(ch + 30, 28);
            W32(ch + 38, 0100644u << 16);
            W32(ch + 42, 0xFFFFFFFF);
            W16(cx, 0x0001); W16(cx + 2, 24); W64(cx + 4, usize); W64(cx + 12, csize); W64(cx + 20, offset);
            [central appendBytes:ch length:46]; [central appendData:nameData]; [central appendBytes:cx length:28];
            count++;
        }
    }
    free(in); free(zbuf);
    [fm removeItemAtURL:manifestURL error:nil];
    if (!failed && !cancelled) {
        uint64_t cdOff = (uint64_t)ftello(o);
        failed = fwrite(central.bytes, 1, central.length, o) != central.length;
        uint64_t z64 = (uint64_t)ftello(o);
        uint8_t e64[56] = {0}, loc[20] = {0}, eocd[22] = {0};
        W32(e64, 0x06064b50); W64(e64 + 4, 44); W16(e64 + 12, 45); W16(e64 + 14, 45);
        W64(e64 + 24, count); W64(e64 + 32, count); W64(e64 + 40, central.length); W64(e64 + 48, cdOff);
        W32(loc, 0x07064b50); W64(loc + 8, z64); W32(loc + 16, 1);
        W32(eocd, 0x06054b50); W16(eocd + 8, 0xFFFF); W16(eocd + 10, 0xFFFF); W32(eocd + 12, 0xFFFFFFFF); W32(eocd + 16, 0xFFFFFFFF);
        failed = failed || fwrite(e64, 1, 56, o) != 56 || fwrite(loc, 1, 20, o) != 20 || fwrite(eocd, 1, 22, o) != 22;
    }
    failed = (fclose(o) != 0) || failed;
    if (failed || cancelled || !count) {
        [fm removeItemAtURL:zip error:nil];
        if (problem) *problem = cancelled ? @"Đã dừng sao lưu" : @"Không ghi được tệp sao lưu (máy có thể đã hết dung lượng)";
        return nil;
    }
    NSNumber *size = nil; [zip getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
    if (bytesOut) *bytesOut = size.unsignedLongLongValue;
    PVLog(@"backup: made");
    return zip;
}

#pragma mark - Running on after the user leaves (iOS 26 continued processing)

/// A job the user started keeps running after they leave Zalo, with iOS's own
/// progress panel, through BGContinuedProcessingTask (iOS 26+). Older iOS, or a
/// refused request: the short background time a normal app gets.
@interface PVXLongJob : NSObject
@property (nonatomic, copy) void (^work)(void (^progress)(double fraction, NSString *subtitle), BOOL (^stop)(void), void (^finish)(BOOL ok));
@property (nonatomic, copy) NSString *title;
@property (atomic) BOOL expired;
@end
@implementation PVXLongJob
@end

static NSMutableDictionary<NSString *, PVXLongJob *> *gJobs;
static NSString *PVXTaskPrefix(void) { return [NSBundle.mainBundle.bundleIdentifier stringByAppendingString:@".pvbackup."]; }

static void PVXRunJob(PVXLongJob *job, id task) {
    NSProgress *prog = task ? [task valueForKey:@"progress"] : nil;
    prog.totalUnitCount = 1000;
    UIBackgroundTaskIdentifier bg = task ? UIBackgroundTaskInvalid : [UIApplication.sharedApplication beginBackgroundTaskWithExpirationHandler:^{ job.expired = YES; }];
    if (task) [task setValue:[^{ job.expired = YES; } copy] forKey:@"expirationHandler"];
    __block NSTimeInterval last = 0;
    job.work(^(double fraction, NSString *subtitle) {
        prog.completedUnitCount = (int64_t)(MIN(MAX(fraction, 0), 1) * 1000);
        NSTimeInterval now = NSDate.timeIntervalSinceReferenceDate;
        if (task && subtitle && now - last > 1) {
            last = now;
            SEL upd = NSSelectorFromString(@"updateTitle:subtitle:");
            if ([task respondsToSelector:upd]) ((void (*)(id, SEL, id, id))objc_msgSend)(task, upd, job.title, subtitle);
        }
    }, ^BOOL { return job.expired; }, ^(BOOL ok) {
        SEL fin = NSSelectorFromString(@"setTaskCompletedWithSuccess:");
        if (task && [task respondsToSelector:fin]) ((void (*)(id, SEL, BOOL))objc_msgSend)(task, fin, ok);
        if (bg != UIBackgroundTaskInvalid) dispatch_async(dispatch_get_main_queue(), ^{ [UIApplication.sharedApplication endBackgroundTask:bg]; });
    });
}

static void PVXStartLongJob(NSString *title, PVXLongJob *job) {
    job.title = title;
    Class req = NSClassFromString(@"BGContinuedProcessingTaskRequest"), sched = NSClassFromString(@"BGTaskScheduler");
    if (req && sched) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{ gJobs = [NSMutableDictionary dictionary]; });
        NSString *ident = [PVXTaskPrefix() stringByAppendingString:NSUUID.UUID.UUIDString];
        @synchronized (gJobs) { gJobs[ident] = job; }
        void (^handler)(id) = ^(id task) {
            PVXLongJob *j; @synchronized (gJobs) { j = gJobs[ident]; [gJobs removeObjectForKey:ident]; }
            if (!j) { ((void (*)(id, SEL, BOOL))objc_msgSend)(task, NSSelectorFromString(@"setTaskCompletedWithSuccess:"), NO); return; }
            PVXRunJob(j, task);
        };
        BOOL registered = NO;
        @try {
            registered = ((BOOL (*)(id, SEL, id, id, id))objc_msgSend)([sched valueForKey:@"sharedScheduler"],
                NSSelectorFromString(@"registerForTaskWithIdentifier:usingQueue:launchHandler:"), ident, nil, handler);
        } @catch (NSException *e) { registered = NO; }
        id r = ((id (*)(id, SEL, id, id, id))objc_msgSend)([req alloc], NSSelectorFromString(@"initWithIdentifier:title:subtitle:"), ident, title, @"Đang bắt đầu…");
        NSError *err = nil;
        BOOL ok = NO;
        @try { ok = registered && r && ((BOOL (*)(id, SEL, id, NSError **))objc_msgSend)([sched valueForKey:@"sharedScheduler"], NSSelectorFromString(@"submitTaskRequest:error:"), r, &err); }
        @catch (NSException *e) { ok = NO; }
        if (ok) { PVLog(@"backup: continued task"); return; }
        @synchronized (gJobs) { [gJobs removeObjectForKey:ident]; }
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ PVXRunJob(job, nil); });
}

#pragma mark - Backup: reading the .zip back

static uint16_t U16(const uint8_t *p) { return (uint16_t)(p[0] | p[1] << 8); }
static uint32_t U32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static uint64_t U64(const uint8_t *p) { return (uint64_t)U32(p) | (uint64_t)U32(p + 4) << 32; }

/// A clean relative path inside the archive (no "..", no absolute path), with
/// the archive's own top folder taken off.
static NSString *PVXCleanPath(NSString *raw) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *p in [raw componentsSeparatedByString:@"/"]) {
        if (!p.length || [p isEqualToString:@"."]) continue;
        if ([p isEqualToString:@".."]) return nil;
        [parts addObject:p];
    }
    if (parts.count < 2) return nil;
    [parts removeObjectAtIndex:0];
    NSString *top = parts.firstObject;
    if (![@[ @"Documents", @"Library", @"AppGroup", @"zalo-backup.json" ] containsObject:top]) return nil;
    return [parts componentsJoinedByString:@"/"];
}

/// Unpacks a .zip (stored or deflate, zip64 aware) into `dst`. Off the main thread.
static BOOL PVXUnzip(NSURL *zipURL, NSURL *dst, NSUInteger *countOut, NSString **problem,
                     void (^progress)(unsigned long long done, unsigned long long total), BOOL (^stop)(void)) {
    FILE *f = fopen(zipURL.path.fileSystemRepresentation, "rb");
    if (!f) { if (problem) *problem = @"Không mở được tệp"; return NO; }
    BOOL ok = NO;
    uint8_t *tail = NULL, *cd = NULL;
    NSFileManager *fm = NSFileManager.defaultManager;
    @try {
        fseeko(f, 0, SEEK_END);
        off_t size = ftello(f);
        size_t tl = (size_t)MIN((off_t)(65536 + 22), size);
        tail = malloc(tl);
        fseeko(f, size - (off_t)tl, SEEK_SET);
        if (fread(tail, 1, tl, f) != tl) @throw [NSException exceptionWithName:@"zip" reason:@"read" userInfo:nil];
        long e = -1;
        for (long i = (long)tl - 22; i >= 0; i--) if (U32(tail + i) == 0x06054b50) { e = i; break; }
        if (e < 0) @throw [NSException exceptionWithName:@"zip" reason:@"Không tìm thấy cấu trúc ZIP" userInfo:nil];
        uint64_t entries = U16(tail + e + 10), cdSize = U32(tail + e + 12), cdOff = U32(tail + e + 16);
        if ((entries == 0xFFFF || cdSize == 0xFFFFFFFF || cdOff == 0xFFFFFFFF) && e >= 20 && U32(tail + e - 20) == 0x07064b50) {
            uint64_t z64 = U64(tail + e - 20 + 8);
            uint8_t rec[56];
            fseeko(f, (off_t)z64, SEEK_SET);
            if (fread(rec, 1, 56, f) == 56 && U32(rec) == 0x06064b50) { entries = U64(rec + 32); cdSize = U64(rec + 40); cdOff = U64(rec + 48); }
        }
        if (cdSize > 512ULL * 1024 * 1024 || cdOff + cdSize > (uint64_t)size) @throw [NSException exceptionWithName:@"zip" reason:@"Tệp hỏng" userInfo:nil];
        cd = malloc((size_t)cdSize);
        fseeko(f, (off_t)cdOff, SEEK_SET);
        if (fread(cd, 1, (size_t)cdSize, f) != cdSize) @throw [NSException exceptionWithName:@"zip" reason:@"read" userInfo:nil];
        size_t p = 0; NSUInteger written = 0;
        unsigned long long totalIn = (unsigned long long)cdOff, doneIn = 0;
        uint8_t *in = malloc(256 * 1024), *outb = malloc(256 * 1024);
        for (uint64_t n = 0; n < entries && p + 46 <= cdSize; n++) {
            if (U32(cd + p) != 0x02014b50 || p + 46 + U16(cd + p + 28) + U16(cd + p + 30) > cdSize) break;
            @autoreleasepool {
            const uint8_t *h = cd + p;
            uint16_t method = U16(h + 10), nameLen = U16(h + 28), extraLen = U16(h + 30), commentLen = U16(h + 32);
            uint64_t csize = U32(h + 20), usize = U32(h + 24), loff = U32(h + 42);
            NSString *name = [[NSString alloc] initWithBytes:h + 46 length:nameLen encoding:NSUTF8StringEncoding];
            const uint8_t *x = h + 46 + nameLen, *xe = x + extraLen;
            while (x + 4 <= xe) {               // zip64 sizes and offset, in that order, only for the fields that overflowed
                uint16_t id = U16(x), len = U16(x + 2);
                if (id == 0x0001) {
                    const uint8_t *q = x + 4;
                    if (usize == 0xFFFFFFFF && q + 8 <= x + 4 + len) { usize = U64(q); q += 8; }
                    if (csize == 0xFFFFFFFF && q + 8 <= x + 4 + len) { csize = U64(q); q += 8; }
                    if (loff == 0xFFFFFFFF && q + 8 <= x + 4 + len) { loff = U64(q); q += 8; }
                }
                x += 4 + len;
            }
            p += 46 + nameLen + extraLen + commentLen;
            NSString *rel = name ? PVXCleanPath(name) : nil;
            if (!rel || [name hasSuffix:@"/"]) continue;
            if (method != 0 && method != 8) continue;
            uint8_t lh[30];
            fseeko(f, (off_t)loff, SEEK_SET);
            if (fread(lh, 1, 30, f) != 30 || U32(lh) != 0x04034b50) continue;
            fseeko(f, (off_t)(loff + 30 + U16(lh + 26) + U16(lh + 28)), SEEK_SET);
            NSURL *t = [dst URLByAppendingPathComponent:rel];
            [fm createDirectoryAtURL:t.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
            FILE *o = fopen(t.path.fileSystemRepresentation, "wb");
            if (!o) continue;
            uint64_t left = csize, produced = 0;
            BOOL good = YES;
            if (method == 0) {
                while (left) {
                    size_t k = (size_t)MIN(left, (uint64_t)(256 * 1024));
                    if (fread(in, 1, k, f) != k || fwrite(in, 1, k, o) != k) { good = NO; break; }
                    left -= k; produced += k;
                }
            } else {
                z_stream z = {0};
                if (inflateInit2(&z, -MAX_WBITS) != Z_OK) good = NO;
                int st = Z_OK;
                while (good && st != Z_STREAM_END) {
                    if (!z.avail_in) {
                        if (!left) { good = NO; break; }
                        size_t k = (size_t)MIN(left, (uint64_t)(256 * 1024));
                        if (fread(in, 1, k, f) != k) { good = NO; break; }
                        left -= k; z.next_in = in; z.avail_in = (uInt)k;
                    }
                    z.next_out = outb; z.avail_out = 256 * 1024;
                    st = inflate(&z, Z_NO_FLUSH);
                    if (st != Z_OK && st != Z_STREAM_END) { good = NO; break; }
                    size_t got = 256 * 1024 - z.avail_out;
                    if (got && fwrite(outb, 1, got, o) != got) { good = NO; break; }
                    produced += got;
                }
                inflateEnd(&z);
            }
            fclose(o);
            doneIn += csize;
            if (progress) progress(MIN(doneIn, totalIn), totalIn);
            if (stop && stop()) { [fm removeItemAtURL:t error:nil]; @throw [NSException exceptionWithName:@"zip" reason:@"Đã dừng khôi phục" userInfo:nil]; }
            if (!good || produced != usize) { [fm removeItemAtURL:t error:nil]; @throw [NSException exceptionWithName:@"zip" reason:@"Tệp sao lưu bị hỏng hoặc không đủ dung lượng" userInfo:nil]; }
            written++;
            }
        }
        free(in); free(outb);
        if (countOut) *countOut = written;
        ok = written > 0;
        if (!ok && problem) *problem = @"Tệp này không phải bản sao lưu của Zalỏ";
    } @catch (NSException *ex) {
        if (problem) *problem = [ex.reason isEqualToString:@"read"] ? @"Không đọc được tệp" : ex.reason;
        ok = NO;
    }
    free(tail); free(cd);
    fclose(f);
    return ok;
}

/// Runs at launch, before Zalo opens its databases: files from the imported
/// backup replace the current ones, then the staging folder goes.
void PVXApplyPendingRestore(void) {
    NSDictionary *job = [PVXD() dictionaryForKey:kRestore];
    if (!job) return;
    [PVXD() removeObjectForKey:kRestore];
    [PVXD() synchronize];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *stage = [NSURL fileURLWithPath:job[@"stage"] ?: @""];
    if (![fm fileExistsAtPath:stage.path]) return;
    NSString *groupPath = job[@"group"];
    NSDictionary *targets = @{ @"Documents": [PVXHome() URLByAppendingPathComponent:@"Documents"],
                               @"Library": [PVXHome() URLByAppendingPathComponent:@"Library"] };
    NSMutableDictionary *map = [targets mutableCopy];
    if (groupPath.length && [fm fileExistsAtPath:groupPath]) map[@"AppGroup"] = [NSURL fileURLWithPath:groupPath];
    NSUInteger moved = 0;
    for (NSString *top in map) {
        NSURL *from = [stage URLByAppendingPathComponent:top];
        NSDirectoryEnumerator *en = [fm enumeratorAtURL:from includingPropertiesForKeys:@[ NSURLIsDirectoryKey ] options:0 errorHandler:nil];
        NSMutableSet<NSString *> *staged = [NSMutableSet set];
        for (NSURL *u in en) {
            NSNumber *dir = nil; [u getResourceValue:&dir forKey:NSURLIsDirectoryKey error:nil];
            if (!dir.boolValue) [staged addObject:PVXRel(u, en)];
        }
        for (NSString *rel in staged) {
            @autoreleasepool {
                if ([rel hasSuffix:@"-shm"]) continue;                  // SQLite rebuilds it
                NSURL *t = [map[top] URLByAppendingPathComponent:rel];
                [fm createDirectoryAtURL:t.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
                [fm removeItemAtURL:t error:nil];
                // A leftover journal from the current database would be replayed onto the restored one.
                for (NSString *tail in @[ @"-wal", @"-shm", @"-journal" ])
                    if (![staged containsObject:[rel stringByAppendingString:tail]] || [tail isEqualToString:@"-shm"])
                        [fm removeItemAtPath:[t.path stringByAppendingString:tail] error:nil];
                if ([fm moveItemAtURL:[from URLByAppendingPathComponent:rel] toURL:t error:nil]) moved++;
            }
        }
    }
    [fm removeItemAtURL:stage error:nil];
    PVLog(@"backup: restored %lu", (unsigned long)moved);
}

#pragma mark - Settings: Riêng tư & giao diện

@interface PVXPrivacyCtl : UITableViewController <PHPickerViewControllerDelegate, UIColorPickerViewControllerDelegate>
@end
@implementation PVXPrivacyCtl {
    BOOL _pickApp;   // the photo picker is choosing the whole-app wallpaper
}
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Riêng tư & giao diện"; self.view.tintColor = PVBizOrange(); }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 5; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { static const NSInteger rows[] = { 2, 3, 3, 8, 6 }; return s < 5 ? rows[s] : 0; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return @[ @"Ghost Mode", @"Riêng tư", @"Ẩn tab trên thanh dưới", @"Giao diện", @"Liquid Glass" ][s]; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) return @"Người khác không thấy \"Đã xem\" và \"Đang nhập\" của bạn. Muốn ẩn cả trạng thái online, dùng mục \"Hiện trạng thái truy cập\" trong Cài đặt → Quyền riêng tư của chính Zalo.";
    if (s == 2) return @"Thử nghiệm. Đổi xong thoát hẳn Zalỏ rồi mở lại. Nếu có tab mở sai, hãy bật lại tab đó.";
    if (s == 3) return @"Khi đã đặt nền cả app, khung chat dùng chung nền đó. Muốn khung chat dùng ảnh nền riêng thì tắt công tắc \"Chat dùng chung nền cả app\". Màu nhấn dùng cho thanh điều hướng, thanh tab, biểu tượng tìm kiếm tương thích và bong bóng kính.";
    if (s == 4) return @"Kính thật của iOS 26 trở lên. Máy dùng iOS cũ hơn giữ giao diện gốc của Zalo. Đổi xong mở lại khung chat hoặc màn hình đó. Ý tưởng từ ZaloLiquidGlass của LSNguyen.";
    return nil;
}
- (UISwitch *)sw:(NSString *)key sel:(SEL)sel {
    UISwitch *s = [UISwitch new]; s.onTintColor = PVBizOrange(); s.on = [PVXD() boolForKey:key];
    objc_setAssociatedObject(s, @selector(sw:sel:), key, OBJC_ASSOCIATION_COPY_NONATOMIC);
    [s addTarget:self action:sel forControlEvents:UIControlEventValueChanged];
    return s;
}
- (void)flip:(UISwitch *)s {
    NSString *key = objc_getAssociatedObject(s, @selector(sw:sel:));
    if (!key) return;
    [PVXD() setBool:s.on forKey:key];
    if ([key isEqualToString:PVUKeyAwake]) UIApplication.sharedApplication.idleTimerDisabled = s.on;
    if ([key isEqualToString:PVUKeyHideList]) [PVBookUI toast:@"Cuộn danh sách để áp dụng"];
    if ([key hasPrefix:@"pvx.hidetab"]) [PVBookUI toast:@"Thoát hẳn Zalỏ rồi mở lại để áp dụng"];
    if ([key isEqualToString:kChatFollows] || [key isEqualToString:kWallDim] || [key isEqualToString:kAppWallDim] || [key isEqualToString:PVInboxGlassKey] || [key isEqualToString:PVInkKey]) {
        PVXRefreshSurfaces(); return;
    }
    if ([key hasPrefix:@"pvx.glass"]) [PVBookUI toast:@"Mở lại khung chat hoặc màn hình đó để thấy thay đổi"];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    c.textLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    c.textLabel.numberOfLines = 0;
    c.detailTextLabel.font = [UIFont systemFontOfSize:15];
    c.detailTextLabel.numberOfLines = 0; c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    c.selectionStyle = UITableViewCellSelectionStyleNone;
    NSString *title = nil, *detail = nil, *icon = nil, *key = nil;
    if (ip.section == 0 && ip.row == 1) { title = @"Không gửi \"Đã nhận\""; detail = @"Thử nghiệm. Thấy tin bị gửi lại thì tắt"; icon = @"checkmark.circle"; key = PVUKeyNoReceipt; }
    else if (ip.section == 0) { title = @"Bật Ghost Mode"; detail = @"Ẩn Đã xem và Đang nhập"; icon = @"eye.slash.fill"; key = kGhost; }
    else if (ip.section == 1 && ip.row == 2) { title = @"Che danh sách tin nhắn"; detail = @"Làm mờ ảnh, tên, nội dung; chạm vẫn mở được"; icon = @"text.redaction"; key = PVUKeyHideList; }
    else if (ip.section == 1 && ip.row == 0) { title = @"Che màn hình khi ra đa nhiệm"; detail = @"Làm mờ Zalo khi vuốt lên xem các app đang mở"; icon = @"rectangle.on.rectangle.slash"; key = kBlur; }
    else if (ip.section == 1) { title = @"Hỏi lại trước khi gọi"; detail = @"Tránh bấm nhầm gọi thoại / video"; icon = @"phone.badge.checkmark"; key = kCallConfirm; }
    else if (ip.section == 4 && ip.row == 5) { title = @"Tự phối màu biểu tượng"; detail = @"Màu biểu tượng và chữ nhỏ đổi theo ảnh nền cho dễ nhìn"; icon = @"paintbrush.fill"; key = PVInkKey; }
    else if (ip.section == 4 && ip.row == 4) { title = @"Kính ô nhập tin nhắn"; detail = @"Tắt để dùng nền ô nhập gốc của Zalo"; icon = @"text.cursor"; key = PVComposerGlassKey; }
    else if (ip.section == 4 && ip.row == 3) { title = @"Kính trên các tab và danh sách"; detail = @"Năm tab chính và danh sách liên hệ tương thích"; icon = @"rectangle.stack"; key = PVInboxGlassKey; }
    else if (ip.section == 4 && ip.row == 0) { title = @"Bong bóng tin nhắn kính"; detail = @"Tin nhắn chữ, thoại trong khung chat"; icon = @"bubble.left.and.bubble.right.fill"; key = PVGlassBubbleKey; }
    else if (ip.section == 4 && ip.row == 2) { title = @"Thanh tab chỉ có biểu tượng"; detail = @"Bỏ chữ dưới biểu tượng, gọn như iOS 26"; icon = @"dock.rectangle"; key = PVGlassIconTabsKey; }
    else if (ip.section == 4) { title = @"Nút kính trên thanh tiêu đề"; detail = @"Viên kính sau các nút tròn ở đầu màn hình"; icon = @"capsule.fill"; key = PVGlassHeaderKey; }
    else if (ip.section == 2) {
        title = @[ @"Ẩn tab Danh bạ", @"Ẩn tab Khám phá", @"Ẩn tab Nhật ký" ][ip.row];
        icon = @[ @"person.2.fill", @"square.grid.2x2.fill", @"clock.fill" ][ip.row];
        key = [NSString stringWithFormat:kHideTab, (unsigned long)ip.row + 1];
    } else if (ip.row == 7) {
        title = @"Chat dùng chung nền cả app"; detail = @"Tắt để khung chat dùng ảnh nền riêng"; icon = @"bubble.left.and.text.bubble.right"; key = kChatFollows;
    } else if (ip.row == 0) {
        title = @"Ảnh / Video nền khung chat";
        detail = [PVXD() boolForKey:kWall] ? @"Đang dùng nền của bạn · chạm để đổi hoặc bỏ" : @"Chọn ảnh hoặc video từ thư viện";
        icon = @"photo.fill"; c.accessoryType = UITableViewCellAccessoryDisclosureIndicator; c.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (ip.row == 1) { title = @"Làm mờ nhẹ ảnh nền"; detail = @"Chữ và tin nhắn dễ đọc hơn"; icon = @"circle.lefthalf.filled"; key = kWallDim; }
    else if (ip.row == 2) {
        title = @"Màu nhấn";
        NSString *hex = [PVXD() stringForKey:kAccent];
        detail = hex.length ? [@"#" stringByAppendingString:hex] : @"Xanh của Zalo";
        icon = @"paintpalette.fill"; c.accessoryType = UITableViewCellAccessoryDisclosureIndicator; c.selectionStyle = UITableViewCellSelectionStyleDefault;
        UIColor *col = PVXHex(hex); if (col) c.imageView.tintColor = col;
    } else if (ip.row == 3) { title = @"Về màu xanh của Zalo"; icon = @"arrow.uturn.backward"; c.selectionStyle = UITableViewCellSelectionStyleDefault; }
    else if (ip.row == 4) {
        title = @"Ảnh / Video nền cả app";
        detail = [PVXD() boolForKey:kAppWall] ? @"Đang dùng nền của bạn · chạm để đổi hoặc bỏ" : @"Nền động hoặc ảnh tĩnh sau 5 tab chính";
        icon = @"photo.on.rectangle.angled"; c.accessoryType = UITableViewCellAccessoryDisclosureIndicator; c.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (ip.row == 6) { title = @"Giữ màn hình sáng"; detail = @"Khi đang mở Zalo; tốn pin hơn"; icon = @"sun.max.fill"; key = PVUKeyAwake; }
    else { title = @"Làm tối nhẹ nền app"; detail = @"Chữ dễ đọc hơn trên ảnh"; icon = @"circle.lefthalf.filled"; key = kAppWallDim; }
    c.textLabel.text = title; c.detailTextLabel.text = detail;
    UIColor *picked = icon && [icon isEqualToString:@"paintpalette.fill"] ? PVXHex([PVXD() stringForKey:kAccent]) : nil;
    c.imageView.image = picked ? PVTileColored(icon, picked, picked) : PVTile(icon);
    if (key) c.accessoryView = [self sw:key sel:@selector(flip:)];
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section != 3) return;
    if (ip.row == 0 || ip.row == 4) {
        BOOL app = ip.row == 4;
        NSString *onKey = app ? kAppWall : kWall;
        NSURL *file = app ? PVXAppWallURL() : PVXWallURL();
        NSURL *vfile = app ? PVXAppWallVideoURL() : PVXWallVideoURL();
        UIAlertController *s = [UIAlertController alertControllerWithTitle:app ? @"Ảnh / Video nền cả app" : @"Ảnh / Video nền khung chat" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        [s addAction:[UIAlertAction actionWithTitle:@"Chọn ảnh từ thư viện" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            PHPickerConfiguration *cfg = [PHPickerConfiguration new]; cfg.filter = PHPickerFilter.imagesFilter; cfg.selectionLimit = 1;
            PHPickerViewController *p = [[PHPickerViewController alloc] initWithConfiguration:cfg]; p.delegate = self;
            self->_pickApp = app;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self presentViewController:p animated:YES completion:nil]; });
        }]];
        [s addAction:[UIAlertAction actionWithTitle:@"Chọn video nền (lặp tắt tiếng)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            PHPickerConfiguration *cfg = [PHPickerConfiguration new]; cfg.filter = PHPickerFilter.videosFilter; cfg.selectionLimit = 1;
            PHPickerViewController *p = [[PHPickerViewController alloc] initWithConfiguration:cfg]; p.delegate = self;
            self->_pickApp = app;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self presentViewController:p animated:YES completion:nil]; });
        }]];
        if ([PVXD() boolForKey:onKey])
            [s addAction:[UIAlertAction actionWithTitle:@"Bỏ nền" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
                [PVXD() setBool:NO forKey:onKey]; PVXRefreshSurfaces();
                [NSFileManager.defaultManager removeItemAtURL:file error:nil];
                [NSFileManager.defaultManager removeItemAtURL:vfile error:nil];
                [self.tableView reloadData];
                [PVBookUI toast:@"Đã gỡ nền đã chọn"];
            }]];
        [s addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];
        s.popoverPresentationController.sourceView = [t cellForRowAtIndexPath:ip];
        [self presentViewController:s animated:YES completion:nil];
    } else if (ip.row == 2) {
        UIColorPickerViewController *p = [UIColorPickerViewController new];
        p.delegate = self; p.supportsAlpha = NO;
        p.selectedColor = PVXHex([PVXD() stringForKey:kAccent]) ?: [UIColor colorWithRed:0 green:0.41 blue:1 alpha:1];
        [self presentViewController:p animated:YES completion:nil];
    } else if (ip.row == 3) {
        [PVXD() removeObjectForKey:kAccent];
        [t reloadData];
        [PVBookUI toast:@"Thoát hẳn Zalỏ rồi mở lại để về màu gốc"];
    }
}
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)p { [self saveColor:p.selectedColor]; }
- (void)saveColor:(UIColor *)c {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![c getRed:&r green:&g blue:&b alpha:&a]) return;
    NSString *hex = [NSString stringWithFormat:@"%02X%02X%02X", (int)lround(MIN(MAX(r, 0), 1) * 255), (int)lround(MIN(MAX(g, 0), 1) * 255), (int)lround(MIN(MAX(b, 0), 1) * 255)];
    [PVXD() setObject:hex forKey:kAccent];
    [self.tableView reloadData];
    [PVBookUI toast:@"Thoát hẳn Zalỏ rồi mở lại để đổi màu"];
}
- (void)savePickedWallpaper:(UIImage *)img app:(BOOL)app {
    if (!img || !isfinite(img.size.width) || !isfinite(img.size.height) || img.size.width<=0 || img.size.height<=0) {
        dispatch_async(dispatch_get_main_queue(),^{ [PVBookUI toast:@"Không tải được ảnh. Hãy thử một ảnh khác."]; });
        return;
    }
    CGFloat k = MIN(1, 2000 / MAX(img.size.width, img.size.height));
    CGSize s = CGSizeMake(MAX(1,round(img.size.width * k)), MAX(1,round(img.size.height * k)));
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat]; fmt.scale = 1; fmt.opaque = YES;
    UIImage *small = [[[UIGraphicsImageRenderer alloc] initWithSize:s format:fmt] imageWithActions:^(UIGraphicsImageRendererContext *ctx) { [img drawInRect:CGRectMake(0, 0, s.width, s.height)]; }];
    BOOL ok = [UIImageJPEGRepresentation(small, 0.88) writeToURL:app ? PVXAppWallURL() : PVXWallURL() options:NSDataWritingAtomic|NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil];
    if (ok) [NSFileManager.defaultManager removeItemAtURL:app ? PVXAppWallVideoURL() : PVXWallVideoURL() error:nil];
    dispatch_async(dispatch_get_main_queue(), ^{
        // Picking a chat picture means wanting to see it.
        if (ok) { [PVXD() setBool:YES forKey:app ? kAppWall : kWall]; if (!app) [PVXD() setBool:NO forKey:kChatFollows]; PVXRefreshSurfaces(); }
        [self.tableView reloadData];
        [PVBookUI toast:!ok ? @"Không lưu được ảnh" : app ? @"Đã đặt ảnh nền, quay về các tab để xem" : @"Đã đặt ảnh nền, mở một khung chat để xem"];
    });
}
- (void)savePickedVideo:(NSURL *)url app:(BOOL)app {
    NSNumber *size = nil;
    if (!url.isFileURL || ![url getResourceValue:&size forKey:NSURLFileSizeKey error:nil] ||
        !size.unsignedLongLongValue || size.unsignedLongLongValue > 120ULL*1024*1024) {
        dispatch_async(dispatch_get_main_queue(),^{ [PVBookUI toast:@"Chọn video hợp lệ (tối đa 120 MB)."]; });
        return;
    }
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    if (asset.hasProtectedContent || ![asset tracksWithMediaType:AVMediaTypeVideo].count) {
        dispatch_async(dispatch_get_main_queue(),^{ [PVBookUI toast:@"Video không đọc được hoặc được bảo vệ."]; });
        return;
    }
    NSURL *dst = app ? PVXAppWallVideoURL() : PVXWallVideoURL();
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm removeItemAtURL:dst error:nil];
    NSError *err = nil;
    BOOL ok = [fm copyItemAtURL:url toURL:dst error:&err];
    if (ok) {
        [fm setAttributes:@{NSFileProtectionKey: NSFileProtectionCompleteUntilFirstUserAuthentication} ofItemAtPath:dst.path error:nil];
        AVAssetImageGenerator *gen = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
        gen.appliesPreferredTrackTransform = YES;
        gen.maximumSize = CGSizeMake(1280, 1280);
        CGImageRef cg = [gen copyCGImageAtTime:CMTimeMakeWithSeconds(0.1, 600) actualTime:NULL error:nil];
        if (cg) {
            UIImage *poster = [UIImage imageWithCGImage:cg]; CGImageRelease(cg);
            [UIImageJPEGRepresentation(poster, 0.82) writeToURL:app ? PVXAppWallURL() : PVXWallURL() options:NSDataWritingAtomic|NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil];
        }
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        // Picking a chat picture means wanting to see it.
        if (ok) { [PVXD() setBool:YES forKey:app ? kAppWall : kWall]; if (!app) [PVXD() setBool:NO forKey:kChatFollows]; PVXRefreshSurfaces(); }
        [self.tableView reloadData];
        [PVBookUI toast:!ok ? @"Không lưu được video nền." : app ? @"Đã đặt video nền cả app" : @"Đã đặt video nền khung chat"];
    });
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!results.count) return;
    NSItemProvider *ip = results.firstObject.itemProvider;
    BOOL app = _pickApp;
    if ([ip hasItemConformingToTypeIdentifier:UTTypeMovie.identifier]) {
        [ip loadFileRepresentationForTypeIdentifier:UTTypeMovie.identifier completionHandler:^(NSURL *url, NSError *err) {
            if (!url || err) { dispatch_async(dispatch_get_main_queue(),^{ [PVBookUI toast:@"Không tải được video đã chọn."]; }); return; }
            [self savePickedVideo:url app:app];
        }];
        return;
    }
    void (^fallbackFile)(void) = ^{
        if (![ip hasItemConformingToTypeIdentifier:UTTypeImage.identifier]) {
            dispatch_async(dispatch_get_main_queue(),^{ [PVBookUI toast:@"Không đọc được ảnh đã chọn."]; });
            return;
        }
        [ip loadFileRepresentationForTypeIdentifier:UTTypeImage.identifier completionHandler:^(NSURL *url, NSError *err) {
            UIImage *decoded = nil;
            if (url && !err) {
                CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
                if (src) {
                    NSDictionary *opts = @{(__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
                                           (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform:@YES,
                                           (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize:@2000};
                    CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
                    CFRelease(src);
                    if (cg) { decoded = [UIImage imageWithCGImage:cg]; CGImageRelease(cg); }
                }
            }
            [self savePickedWallpaper:decoded app:app];
        }];
    };
    if ([ip canLoadObjectOfClass:UIImage.class]) {
        [ip loadObjectOfClass:UIImage.class completionHandler:^(id<NSItemProviderReading> obj, NSError *e) {
            UIImage *img = [(id)obj isKindOfClass:UIImage.class] ? (UIImage *)obj : nil;
            if (!e && img && isfinite(img.size.width) && isfinite(img.size.height) && img.size.width>0 && img.size.height>0) {
                [self savePickedWallpaper:img app:app];
            } else {
                fallbackFile();
            }
        }];
    } else {
        fallbackFile();
    }
}
@end

UIViewController *PVXPrivacyController(void) { return [PVXPrivacyCtl new]; }

#pragma mark - Settings: Sao lưu & khôi phục

@interface PVXBackupCtl : UITableViewController <UIDocumentPickerDelegate>
@end
@implementation PVXBackupCtl { BOOL _busy; NSString *_status; __weak UIDocumentPickerViewController *_exportPicker; NSURL *_exportFile; }
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Sao lưu và khôi phục"; self.view.tintColor = PVBizOrange(); }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return 1; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) return @"Gói tin nhắn, ảnh, video và cài đặt của Zalo trên máy này thành một tệp .zip, rồi bạn chọn nơi lưu (Tệp, iCloud Drive, Google Drive…). Giữ tệp riêng tư vì có dữ liệu cá nhân. Bộ nhớ đệm và tệp phong cách của Zalỏ được bỏ qua. Cần trống dung lượng bằng cỡ dữ liệu Zalo. Từ iOS 26, bạn thoát Zalỏ trong lúc chờ cũng được: iPhone hiện thanh tiến độ và sao lưu vẫn chạy tiếp.";
    return @"Chọn tệp .zip đã xuất. Zalỏ giải nén trước, rồi đặt dữ liệu vào chỗ ở lần mở Zalỏ tiếp theo. Dữ liệu hiện có sẽ bị thay bằng bản sao lưu. Nên đăng nhập đúng tài khoản cũ trước khi khôi phục.";
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    c.textLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    c.textLabel.textColor = PVBizOrange();
    c.detailTextLabel.numberOfLines = 0; c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    c.imageView.tintColor = PVBizOrange();
    if (ip.section == 0) {
        NSDate *last = [NSUserDefaults.standardUserDefaults objectForKey:@"pv.export.date"];
        c.detailTextLabel.text = [last isKindOfClass:NSDate.class] ?
            [@"Lần xuất gần nhất · " stringByAppendingString:[NSDateFormatter localizedStringFromDate:last dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle]] :
            @"Chọn iCloud Drive hoặc thư mục trong Tệp";
    }
    c.textLabel.text = ip.section == 0 ? @"Xuất bản sao lưu (.zip)" : @"Khôi phục từ tệp .zip";
    c.imageView.image = PVTile(ip.section == 0 ? @"archivebox.fill" : @"arrow.down.doc.fill");
    if (_busy && _status) {
        c.detailTextLabel.text = _status;
        UIActivityIndicatorView *spin = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [spin startAnimating]; c.accessoryView = spin;
    }
    return c;
}
- (void)setBusy:(BOOL)b status:(NSString *)s { _busy = b; _status = s; [self.tableView reloadData]; }
/// Progress text, at most a few times a second.
- (void)showStatus:(NSString *)s {
    static NSTimeInterval last;
    NSTimeInterval now = NSDate.timeIntervalSinceReferenceDate;
    if (!_busy || now - last < 0.3) return;
    last = now; _status = s; [self.tableView reloadData];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (_busy) { [PVBookUI toast:@"Đang xử lý, chờ chút"]; return; }
    if (ip.section == 0) {
        [self setBusy:YES status:@"Đang gom tin nhắn, ảnh, video…"];
        __weak typeof(self) weakSelf = self;
        PVXLongJob *job = [PVXLongJob new];
        job.work = ^(void (^progress)(double, NSString *), BOOL (^stop)(void), void (^finish)(BOOL)) {
            NSString *problem = nil; unsigned long long bytes = 0;
            NSURL *zip = PVXMakeBackup(&problem, &bytes, ^(unsigned long long d, unsigned long long t) {
                double f = t ? (double)d / t : 0;
                NSString *sub = [NSString stringWithFormat:@"%.0f%% · %.0f / %.0f MB", f * 100, d / 1048576.0, t / 1048576.0];
                progress(f, sub);
                dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf showStatus:[@"Đang sao lưu " stringByAppendingString:sub]]; });
            }, stop);
            finish(zip != nil);
            dispatch_async(dispatch_get_main_queue(), ^{
                PVXBackupCtl *me = weakSelf;
                if (!me) { if (zip) [NSFileManager.defaultManager removeItemAtURL:zip error:nil]; return; }
                [me setBusy:NO status:nil];
                if (!zip) { [PVBookUI toast:problem ?: @"Không tạo được bản sao lưu"]; return; }
                [PVBookUI toast:[NSString stringWithFormat:@"Đã tạo bản sao lưu %.0f MB, chọn nơi lưu", bytes / 1048576.0]];
                UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForExportingURLs:@[ zip ] asCopy:YES];
                me->_exportPicker = p; me->_exportFile = zip;
                p.delegate = me;
                [me presentViewController:p animated:YES completion:nil];
            });
        };
        PVXStartLongJob(@"Sao lưu Zalo", job);
    } else {
        UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[ UTTypeZIP ] asCopy:YES];
        p.delegate = self;
        [self presentViewController:p animated:YES completion:nil];
    }
}
- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *u = urls.firstObject;
    if (c == _exportPicker) {
        [self finishExport:u];
        return;
    }
    if (!u) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Khôi phục bản sao lưu?"
        message:@"Tin nhắn, ảnh, video và cài đặt Zalo hiện có trên máy này sẽ bị thay bằng dữ liệu trong tệp. Không hoàn tác được."
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Khôi phục" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { [self restoreFrom:u]; }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)c {
    if (c == _exportPicker) [self finishExport:nil];
}
- (void)finishExport:(NSURL *)destination {
    if (_exportFile && ![destination.URLByStandardizingPath isEqual:_exportFile.URLByStandardizingPath])
        [NSFileManager.defaultManager removeItemAtURL:_exportFile error:nil];
    _exportFile = nil;
    _exportPicker = nil;
    if (destination) {
        [NSUserDefaults.standardUserDefaults setObject:NSDate.date forKey:@"pv.export.date"];
        [self.tableView reloadData];
        [PVBookUI toast:@"Đã xuất tệp sao lưu"];
    }
}
- (void)restoreFrom:(NSURL *)u {
    [self setBusy:YES status:@"Đang giải nén bản sao lưu…"];
    __weak typeof(self) weakSelf = self;
    PVXLongJob *job = [PVXLongJob new];
    job.work = ^(void (^progress)(double, NSString *), BOOL (^stop)(void), void (^finish)(BOOL)) {
        BOOL scoped = [u startAccessingSecurityScopedResource];
        NSURL *stage = [[PVXHome() URLByAppendingPathComponent:@"Library"] URLByAppendingPathComponent:@"PVRestore" isDirectory:YES];
        [NSFileManager.defaultManager removeItemAtURL:stage error:nil];
        NSString *problem = nil; NSUInteger n = 0;
        BOOL ok = PVXUnzip(u, stage, &n, &problem, ^(unsigned long long d, unsigned long long t) {
            double f = t ? (double)d / t : 0;
            NSString *sub = [NSString stringWithFormat:@"%.0f%% · %.0f / %.0f MB", f * 100, d / 1048576.0, t / 1048576.0];
            progress(f, sub);
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf showStatus:[@"Đang giải nén " stringByAppendingString:sub]]; });
        }, stop);
        if (scoped) [u stopAccessingSecurityScopedResource];
        [NSFileManager.defaultManager removeItemAtURL:u error:nil];   // the picker's copy
        if (ok) {
            NSMutableDictionary *job = [@{ @"stage": stage.path } mutableCopy];
            NSString *group = PVXGroup().path; if (group) job[@"group"] = group;
            [PVXD() setObject:job forKey:kRestore];
            [PVXD() synchronize];
            PVLog(@"backup: staged");
        } else [NSFileManager.defaultManager removeItemAtURL:stage error:nil];
        finish(ok);
        dispatch_async(dispatch_get_main_queue(), ^{
            PVXBackupCtl *me = weakSelf;
            if (!me) return;
            [me setBusy:NO status:nil];
            if (!ok) { [PVBookUI toast:problem ?: @"Không khôi phục được"]; return; }
            UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Sẵn sàng khôi phục"
                message:[NSString stringWithFormat:@"Đã giải nén %lu tệp. Thoát hẳn Zalỏ (vuốt tắt) rồi mở lại: dữ liệu sẽ được đặt vào trước khi Zalo mở.", (unsigned long)n]
                preferredStyle:UIAlertControllerStyleAlert];
            [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
            [me presentViewController:a animated:YES completion:nil];
        });
    };
    PVXStartLongJob(@"Khôi phục Zalo", job);
}
@end

UIViewController *PVXBackupController(void) { return [PVXBackupCtl new]; }
