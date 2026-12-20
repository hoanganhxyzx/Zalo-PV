// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVClip.h"
#import "PVPreview.h"
#import "PVMedia.h"
#import "PVBookUI.h"
#import "PVDiagnostics.h"

static UIViewController *presented;
static void (^albumEvent)(BOOL);
void PVPresentDetached(UIViewController *vc, UIView *source) { presented = vc; }
UIColor *PVBizOrange(void) { return UIColor.systemOrangeColor; }
void PVLog(NSString *fmt, ...) {
    if ([fmt hasPrefix:@"clip: "]) NSLog(@"event %@",fmt);
    if (![fmt isEqual:@"album: %@"]) return;
    va_list args; va_start(args,fmt);
    NSString *message = va_arg(args,NSString *);
    va_end(args);
    dispatch_async(dispatch_get_main_queue(),^{
        // Finishing a test releases the global callback. Keep it alive until return.
        void (^callback)(BOOL) = [albumEvent copy];
        NSLog(@"fixture saved=%d callback=%d",[message isEqual:@"saved"],callback != nil);
        if (callback) callback([message isEqual:@"saved"]);
    });
}
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"
@implementation PVBookUI
+ (void)toast:(NSString *)message { NSLog(@"Album result %@",message); }
@end
#pragma clang diagnostic pop

// No traffic to the service. A synthetic master playlist uses CRLF, relative
// paths and two independent HTTP responses containing the generated movie.
@interface AlbumFixture : NSURLProtocol
@end
@implementation AlbumFixture
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return [request.URL.host isEqual:@"video.invalid"]; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)stopLoading {}
- (void)startLoading {
    NSURL *u = self.request.URL;
    NSString *name = u.lastPathComponent;
    NSData *data = nil;
    if ([name isEqual:@"master.m3u8"])
        data = [@"#EXTM3U\r\n#EXT-X-STREAM-INF:BANDWIDTH=4000\r\nclip.m3u8\r\n" dataUsingEncoding:NSUTF8StringEncoding];
    else if ([name isEqual:@"clip.m3u8"])
        data = [@"#EXTM3U\n#EXT-X-MAP:URI=\"head.mp4\"\n#EXTINF:1,\nrest.m4s\n#EXT-X-ENDLIST\n" dataUsingEncoding:NSUTF8StringEncoding];
    else {
        NSData *video = [NSData dataWithContentsOfURL:[NSBundle.mainBundle URLForResource:@"converted" withExtension:@"mp4"]];
        if ([name isEqual:@"head.mp4"]) data = [video subdataWithRange:NSMakeRange(0,32)];
        if ([name isEqual:@"rest.m4s"]) data = [video subdataWithRange:NSMakeRange(32,video.length-32)];
    }
    NSHTTPURLResponse *resp = [[NSHTTPURLResponse alloc] initWithURL:u statusCode:data?200:404 HTTPVersion:@"HTTP/1.1" headerFields:nil];
    [self.client URLProtocol:self didReceiveResponse:resp cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    if (data) [self.client URLProtocol:self didLoadData:data];
    [self.client URLProtocolDidFinishLoading:self];
}
@end

// Drive the real confirm button only when AVKit has rendered the test movie.
static void selectPreview(PVPreview *preview, NSUInteger tries, void (^finish)(BOOL,NSString *)) {
    UIButton *confirm = nil;
    for (UIView *stack in preview.view.subviews)
        if ([stack isKindOfClass:UIStackView.class])
            for (UIView *entry in ((UIStackView *)stack).arrangedSubviews)
                if ([entry isKindOfClass:UIButton.class]) confirm = (UIButton *)entry;
    if (confirm.enabled && [confirm.currentTitle isEqual:@"Lưu clip này vào Ảnh"] && confirm.window && CGRectGetHeight(confirm.bounds) > 0) {
        NSLog(@"fixture confirming visible movie");
        [confirm sendActionsForControlEvents:UIControlEventTouchUpInside];
        return;
    }
    if (!tries) { finish(NO,@"preview did not become ready"); return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC), dispatch_get_main_queue(),^{
        selectPreview(preview,tries-1,finish);
    });
}

static void exerciseClip(UIView *root, NSURL *src, BOOL denied, void (^finish)(BOOL,NSString *)) {
    NSString *sample = @"2026-12-20 08:20:20 +0000 clip: preview\n2026-12-20 08:20:21 +0000 download: https://user.invalid/private\n2026-12-20 08:20:22 +0000 secret\n";
    NSString *filtered = PVPublicDiagnostics(sample);
    if (![filtered containsString:@"clip: preview"] || [filtered containsString:@"private"] || [filtered containsString:@"secret"]) {
        finish(NO,@"diagnostics"); return;
    }
    NSURL *ts = [src.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"unplayable.ts"];
    PVPreview *fallback = [[PVPreview alloc] initWithMovies:@[ts] onSelect:^(NSURL *url) {} onBrowse:^{}];
    [fallback loadViewIfNeeded];
    UIButton *trySave = [fallback valueForKey:@"save"];
    if (!trySave.enabled || ![[fallback valueForKey:@"unverified"] boolValue]) {
        finish(NO,@"TS fallback disabled"); return;
    }
    PVMedia *media = PVMedia.shared;
    [media start];
    UIScrollView *host = [[UIScrollView alloc] initWithFrame:root.bounds];
    [root addSubview:host];
    UICollectionViewCell *cell = [[UICollectionViewCell alloc] initWithFrame:host.bounds];
    [host addSubview:cell];
    [media attachDownloadButtonToCell:cell];
    UIButton *button = (UIButton *)cell.contentView.subviews.lastObject;
    if (![button isKindOfClass:UIButton.class]) { finish(NO,@"no button"); return; }
    void (^tap)(void) = ^{ [button sendActionsForControlEvents:UIControlEventTouchUpInside]; };
    tap();
    if (![presented isKindOfClass:UIAlertController.class]) { finish(NO,@"empty selection"); return; }
    // No matching URL for the cell. Open the explicit chooser and hold it
    // while another item arrives. The selected URL must not change.
    [media noteVideoURL:src];
    tap();
    if (![presented isKindOfClass:UINavigationController.class] ||
        ![((UINavigationController *)presented).topViewController isKindOfClass:PVPreview.class]) {
        finish(NO,@"no recent preview"); return;
    }
    UINavigationController *recent = (UINavigationController *)presented;
    [media noteVideoURL:[src.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"missing.mp4"]];
    presented = nil;
    NSURL *master = [NSURL URLWithString:@"https://video.invalid/12345678/master.m3u8"];
    [media noteZChannelPrecache:master];
    [media noteZChannelPrecache:master];
    tap();
    if (![presented isKindOfClass:UINavigationController.class] ||
        ![((UINavigationController *)presented).topViewController isKindOfClass:PVPreview.class]) {
        finish(NO,@"no explicit preview"); return;
    }
    NSArray *merged = [((UINavigationController *)presented).topViewController valueForKey:@"urls"];
    if (merged.count != 3 || ![merged[1] isEqual:src] || ![merged.lastObject isEqual:master]) {
        finish(NO,@"recent and preload merge order"); return;
    }
    presented = nil;
    AVPlayerLayer *layer = [AVPlayerLayer playerLayerWithPlayer:[AVPlayer playerWithURL:src]];
    layer.frame = host.bounds;
    [host.layer insertSublayer:layer atIndex:0];
    BOOL ambiguous = NO;
    if (!PVCurrentAsset(cell,&ambiguous) || ambiguous) { finish(NO,@"sibling not detected"); return; }
    AVPlayerLayer *extra = [AVPlayerLayer playerLayerWithPlayer:[AVPlayer playerWithURL:src]];
    extra.frame = host.bounds;
    [host.layer addSublayer:extra];
    if (PVCurrentAsset(cell,&ambiguous) || !ambiguous) { finish(NO,@"ambiguous selection"); return; }
    extra.hidden = YES;
    __block int step = 0;
    albumEvent = ^(BOOL saved) {
        if (saved == denied) { finish(NO,step ? @"playlist write" : @"direct write"); return; }
        if (step++ == 0) {
            [layer removeFromSuperlayer];
            UIViewController *bound = [UIViewController new];
            bound.view.frame = cell.contentView.bounds;
            [cell.contentView insertSubview:bound.view atIndex:0];
            [media notePlayer:bound item:master];
            dispatch_async(dispatch_get_main_queue(),^{
                if (!bound.view.window) { finish(NO,@"playback view"); return; }
                tap(); if (presented) finish(NO,@"visible item");
            });
        } else if (step == 2) {
            dispatch_async(dispatch_get_main_queue(),^{
                [root.window.rootViewController presentViewController:recent animated:NO completion:^{
                    selectPreview((PVPreview *)recent.topViewController,80,finish);
                }];
            });
        } else {
            if (root.window.rootViewController.presentedViewController) { finish(NO,@"preview still on screen"); return; }
            finish(YES,@"direct + playlist + merge + TS fallback + ambiguous + log filter + AVKit confirmation and dismissal");
            albumEvent = nil;
        }
    };
    tap();
}
