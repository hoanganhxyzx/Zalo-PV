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
    if (![fmt isEqual:@"album: %@"]) return;
    va_list args; va_start(args,fmt);
    NSString *message = va_arg(args,NSString *);
    va_end(args);
    dispatch_async(dispatch_get_main_queue(),^{ if (albumEvent) albumEvent([message isEqual:@"saved"]); });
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

@interface TestCell : UICollectionViewCell
@property(nonatomic,strong) NSDictionary *video;
@end
@implementation TestCell
@end

static void exerciseClip(UIView *root, NSURL *src, BOOL denied, void (^finish)(BOOL,NSString *)) {
    NSString *sample = @"2026-12-20 08:20:20 +0000 clip: preview\n2026-12-20 08:20:21 +0000 download: https://user.invalid/private\n2026-12-20 08:20:22 +0000 secret\n";
    NSString *filtered = PVPublicDiagnostics(sample);
    if (![filtered containsString:@"clip: preview"] || [filtered containsString:@"private"] || [filtered containsString:@"secret"]) {
        finish(NO,@"diagnostics"); return;
    }
    PVMedia *media = PVMedia.shared;
    [media start];
    UIScrollView *host = [[UIScrollView alloc] initWithFrame:root.bounds];
    [root addSubview:host];
    TestCell *cell = [[TestCell alloc] initWithFrame:host.bounds];
    [host addSubview:cell];
    [media attachDownloadButtonToCell:cell];
    UIButton *button = (UIButton *)cell.contentView.subviews.lastObject;
    if (![button isKindOfClass:UIButton.class]) { finish(NO,@"no button"); return; }
    void (^tap)(void) = ^{ [button sendActionsForControlEvents:UIControlEventTouchUpInside]; };
    tap();
    if (![presented isKindOfClass:UIAlertController.class]) { finish(NO,@"empty selection"); return; }
    NSURL *master = [NSURL URLWithString:@"https://video.invalid/12345678/master.m3u8"];
    [media noteZChannelPrecache:master];
    tap();
    if (![presented isKindOfClass:UINavigationController.class] ||
        ![((UINavigationController *)presented).topViewController isKindOfClass:PVPreview.class]) {
        finish(NO,@"no explicit preview"); return;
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
            cell.video = @{@"id":@12345678,@"encodedId":@""};
            dispatch_async(dispatch_get_main_queue(),^{ tap(); if (presented) finish(NO,@"id match"); });
        } else {
            albumEvent = nil;
            finish(YES,@"direct + playlist + unknown + ambiguous + log filter");
        }
    };
    tap();
}
