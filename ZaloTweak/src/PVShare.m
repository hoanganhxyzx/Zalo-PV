// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVShare.h"
#import "PVBookUI.h"
#import <objc/runtime.h>
#import "PVLog.h"

static char PVExportKey;
@interface PVExportSession : NSObject <UIAdaptivePresentationControllerDelegate, UIDocumentPickerDelegate>
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,weak) UIViewController *host;
@property(nonatomic,weak) UIViewController *sheet;
@property(nonatomic,weak) UIWindowScene *scene;
@property(nonatomic,strong) NSURL *url;
@property(nonatomic) BOOL picker, leftApp, finished, closing, waiting;
@property(nonatomic,strong) NSHashTable<UIWindow *> *windowsBefore;
@end

@implementation PVExportSession
// Some share extensions (Claude's among them) hand off to their own app and
// leave their host controller presented, invisible, over Zalo: every touch
// lands on it. After a return from another app, anything still presented
// above our host that is an activity or extension controller is closed.
static BOOL PVIsShareLeftover(UIViewController *vc) {
    if ([vc isKindOfClass:UIActivityViewController.class]) return YES;
    NSString *name = NSStringFromClass(vc.class);
    for (NSString *part in @[ @"Remote", @"Extension", @"SLCompose", @"ShareSheet", @"Activity", @"ServiceViewController" ])
        if ([name rangeOfString:part].location != NSNotFound) return YES;
    return NO;
}
// Sharing to Claude left one extra full-screen window in Zalo's scene after the
// return (log: windows=2), and it took every touch. A window that appeared
// while our sheet was up and is still showing over the screen is hidden; UIKit
// shows its own windows again whenever it needs them.
// A call that rings right after a share brings its own window, and typing brings
// the keyboard's: neither is a leftover.
static BOOL PVIsLiveWindow(UIWindow *w) {
    NSString *name = NSStringFromClass(w.class);
    if ([name containsString:@"Keyboard"] || [name containsString:@"TextEffects"] || [name containsString:@"Call"]) return YES;
    for (UIViewController *vc = w.rootViewController; vc; vc = vc.presentedViewController) {
        if ([NSStringFromClass(vc.class) containsString:@"Call"]) return YES;
        for (UIViewController *child in vc.childViewControllers)
            if ([NSStringFromClass(child.class) containsString:@"Call"]) return YES;
    }
    return NO;
}
- (void)hideExtraWindows {
    UIWindowScene *scene = self.scene;
    NSHashTable *before = self.windowsBefore;
    if (!scene || !before) return;
    UIWindow *mine = self.owner.viewIfLoaded.window ?: self.host.viewIfLoaded.window;
    BOOL tookKey = NO;
    for (UIWindow *w in scene.windows) {
        if (w == mine || w.hidden || [before containsObject:w] || w.alpha < 0.01) continue;
        if ([NSStringFromClass(w.class) isEqualToString:@"PVPillWindow"] || PVIsLiveWindow(w)) continue;
        if (!CGRectContainsRect(w.frame, scene.coordinateSpace.bounds)) continue;
        // Even one that became the key window: then nothing in Zalỏ was key.
        if (w.isKeyWindow) tookKey = YES;
        PVLog(@"share: hid extra window %@ key=%d", NSStringFromClass(w.class), w.isKeyWindow);
        w.hidden = YES;
    }
    if (tookKey && mine && !mine.hidden) [mine makeKeyWindow];
}
// After a share that stayed inside Zalo (3.34 log: "share: finished", "already
// gone", then no touch worked until Zalo was restarted) something invisible was
// left over the screen. Close any share controller still presented anywhere in
// the window, and when nothing is presented any more, let touches pass through
// a presentation container UIKit forgot in the window.
// Where a tap in the middle of the screen would land: the window and the first
// views on the way down. Logged after each share, so a log taken after a
// restart shows what held every touch (3.35.3 still locked after a share).
- (NSString *)touchTarget {
    UIWindowScene *scene = self.scene ?: self.owner.viewIfLoaded.window.windowScene;
    NSArray<UIWindow *> *wins = [scene.windows sortedArrayUsingComparator:^NSComparisonResult(UIWindow *a, UIWindow *b) {
        return a.windowLevel > b.windowLevel ? NSOrderedAscending : a.windowLevel < b.windowLevel ? NSOrderedDescending : NSOrderedSame;
    }];
    for (UIWindow *win in wins) {
        if (win.hidden || win.alpha < .01) continue;
        CGPoint c = CGPointMake(CGRectGetMidX(win.bounds), CGRectGetMidY(win.bounds));
        UIView *hit = [win hitTest:c withEvent:nil];
        if (!hit) continue;
        NSMutableArray *chain = [NSMutableArray array];
        for (UIView *v = hit; v && chain.count < 4; v = v.superview) [chain addObject:NSStringFromClass(v.class)];
        return [NSString stringWithFormat:@"%@(level %.0f key=%d)>%@", NSStringFromClass(win.class), win.windowLevel,
                win.isKeyWindow, [chain componentsJoinedByString:@"<"]];
    }
    return @"-";
}
- (void)releaseStuckOverlays {
    UIWindow *w = self.owner.viewIfLoaded.window ?: self.host.viewIfLoaded.window;
    UIViewController *root = w.rootViewController;
    if (!w || !root) return;
    PVLog(@"share: touch goes to %@", [self touchTarget]);
    for (UIViewController *vc = root.presentedViewController; vc; vc = vc.presentedViewController) {
        if (vc.isBeingDismissed || vc.isBeingPresented || !PVIsShareLeftover(vc)) continue;
        PVLog(@"share: closed %@", NSStringFromClass(vc.class));
        [vc.presentingViewController dismissViewControllerAnimated:NO completion:nil];
        return;
    }
    if (root.presentedViewController || root.transitionCoordinator) return;
    NSMutableString *seen = [NSMutableString string];
    for (UIView *v in w.subviews.reverseObjectEnumerator) {
        NSString *n = NSStringFromClass(v.class);
        [seen appendFormat:@"%@%@", seen.length ? @"," : @"", n];
        if (v.hidden || !v.userInteractionEnabled || [root.view isDescendantOfView:v] || v == root.view) continue;
        if (![n containsString:@"TransitionView"] && ![n containsString:@"DimmingView"]) continue;
        if (!CGRectContainsRect(v.frame, CGRectInset(w.bounds, 1, 1))) continue;
        PVLog(@"share: let touches through %@", n);
        v.userInteractionEnabled = NO;
    }
    PVLog(@"share: after top=%@ views=%@", NSStringFromClass(root.class), seen);
}
- (void)clearLeftovers {
    UIViewController *host = self.host;
    if (!host) return;
    // Inside Zalo too, not only after a visit to another app.
    for (NSNumber *ms in @[ @300, @1200, @2500 ])
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, ms.longLongValue * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
            // A window the share sheet or its extension opened (it stayed over
            // Zalỏ even when the share never left the app) goes too.
            [self hideExtraWindows];
            [self releaseStuckOverlays];
        });
    if (!self.leftApp) return;
    // The sheet usually closes while the user is still in the other app: wait
    // for Zalo to come back before looking (the 3.5.2 log: "already gone"
    // came while Zalo was in the background).
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        __block id token = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
                [NSNotificationCenter.defaultCenter removeObserver:token];
                token = nil;
                [self clearLeftovers];
            }];
        return;
    }
    for (NSNumber *ms in @[ @600, @1500 ])
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, ms.longLongValue * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) [self hideExtraWindows];
        });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 600 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
        UIViewController *above = host.presentedViewController;
        if (!above || above.isBeingPresented || above.isBeingDismissed) return;
        BOOL leftover = NO;
        for (UIViewController *vc = above; vc; vc = vc.presentedViewController)
            if (PVIsShareLeftover(vc)) { leftover = YES; break; }
        if (!leftover) return;
        PVLog(@"share: cleared leftover");
        [host dismissViewControllerAnimated:NO completion:nil];
    });
}
- (BOOL)current {
    return self.host && objc_getAssociatedObject(self.host,&PVExportKey) == self;
}
- (void)releaseSession {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if ([self current]) objc_setAssociatedObject(self.host,&PVExportKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)fail:(NSString *)message {
    if (![self current]) return;
    [self releaseSession];
    if (message.length) [PVBookUI toast:message];
}
- (void)left:(NSNotification *)note {
    if (self.sheet && !self.picker && !self.leftApp) { self.leftApp = YES; PVLog(@"share: left app"); }
#if TARGET_OS_SIMULATOR
    NSLog(@"PVShare background %@",note.name);
#endif
}
- (void)active:(NSNotification *)note {
    if (self.leftApp) PVLog(@"share: back");
    if (self.leftApp || self.finished) [self settle:24];
}
- (void)settle:(NSInteger)tries {
    if (![self current] || self.closing || self.waiting) return;
    if (!self.finished && !self.leftApp) return;
    // Wait a run-loop turn for activation and UIKit's own completion.
    self.waiting = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        self.waiting = NO;
        if (![self current] || self.closing) return;
        UIViewController *host = self.host;
        UIViewController *sheet = self.sheet;
        UIViewController *presenter = sheet.presentingViewController ?: host;
        if (!sheet || presenter.presentedViewController != sheet) { PVLog(@"share: already gone"); [self clearLeftovers]; [self releaseSession]; return; }
        BOOL active = self.scene ? self.scene.activationState == UISceneActivationStateForegroundActive :
            UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
#if TARGET_OS_SIMULATOR
        if (tries == 24 || !tries) NSLog(@"PVShare return active=%d finished=%d nested=%d transition=%d",active,self.finished,
            sheet.presentedViewController != nil,sheet.transitionCoordinator != nil);
#endif
        if (!active || sheet.isBeingDismissed || sheet.isBeingPresented || (sheet.transitionCoordinator && tries > 0)) {
            if (tries > 0) [self settle:tries-1];
            else { PVLog(@"share: gave up"); [self clearLeftovers]; }
            return;
        }
        // UIKit can give the activity sheet its own child controller. Dismissing
        // from the exact presenter closes the entire owned sheet in one step.
        if (presenter.presentedViewController != sheet || [presenter isBeingDismissed]) { PVLog(@"share: busy"); return; }
        self.closing = YES;
        PVLog(@"share: closed by Zalỏ");
        [presenter dismissViewControllerAnimated:NO completion:^{ [self clearLeftovers]; [self releaseSession]; }];
    });
}
- (void)complete {
    if (!self.finished) PVLog(@"share: finished");
    self.finished = YES;
    [self settle:24];
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    if (presentationController.presentedViewController == self.sheet) [self complete];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller { [self complete]; }
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [self complete];
}
- (void)show:(NSInteger)remaining {
    if (![self current]) return;
    UIViewController *host = self.host;
    UIViewController *owner = self.owner;
    if (!owner || !owner.viewIfLoaded.window || owner.view.window.windowScene != self.scene ||
        self.scene.activationState != UISceneActivationStateForegroundActive ||
        (owner.navigationController && owner.navigationController.topViewController != owner)) {
        [self releaseSession]; return;
    }
    UIViewController *other = host.presentedViewController;
    if (other || host.transitionCoordinator || host.isBeingDismissed || host.isBeingPresented) {
        if (other && ![other isKindOfClass:UIAlertController.class] && !other.isBeingDismissed) {
            [self releaseSession]; return;
        }
        if (remaining <= 0) { [self fail:@"Hãy đợi màn hình đóng rồi thử lại."]; return; }
        id<UIViewControllerTransitionCoordinator> transition = other.transitionCoordinator ?: host.transitionCoordinator;
        if ([transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
            dispatch_async(dispatch_get_main_queue(),^{ [self show:remaining-1]; });
        }]) return;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,50*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            [self show:remaining-1];
        });
        return;
    }
    UIViewController *sheet;
    if (self.picker) {
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForExportingURLs:@[self.url] asCopy:YES];
        picker.delegate = self;
        sheet = picker;
    } else {
        UIActivityViewController *activity = [[UIActivityViewController alloc] initWithActivityItems:@[self.url] applicationActivities:nil];
        __weak PVExportSession *weak = self;
        activity.completionWithItemsHandler = ^(UIActivityType type, BOOL sent, NSArray *items, NSError *error) {
            dispatch_async(dispatch_get_main_queue(),^{
                [weak complete];
                if (error && !sent) [PVBookUI toast:@"Chưa gửi được tệp. Hãy thử lại hoặc lưu vào Tệp."];
            });
        };
        sheet = activity;
    }
    self.sheet = sheet;
    self.windowsBefore = [NSHashTable weakObjectsHashTable];
    for (UIWindow *w in self.scene.windows) [self.windowsBefore addObject:w];
    UIPopoverPresentationController *pop = sheet.popoverPresentationController;
    if (pop) {
        pop.sourceView = owner.view;
        pop.sourceRect = CGRectMake(CGRectGetMidX(owner.view.bounds),CGRectGetMidY(owner.view.bounds),1,1);
        pop.permittedArrowDirections = 0;
    }
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    if (self.scene) {
        [center addObserver:self selector:@selector(left:) name:UISceneDidEnterBackgroundNotification object:self.scene];
        [center addObserver:self selector:@selector(active:) name:UISceneDidActivateNotification object:self.scene];
    }
    // A legacy UIApplicationDelegate can have a windowScene but receive
    // only application lifecycle notifications. Coalesce both channels.
    [center addObserver:self selector:@selector(left:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(active:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [host presentViewController:sheet animated:!UIAccessibilityIsReduceMotionEnabled() completion:^{
        if (!sheet.presentationController.delegate) sheet.presentationController.delegate = self;
        PVLog(@"share: presented");
#if TARGET_OS_SIMULATOR
        NSLog(@"PVShare presented attached=%d",host.presentedViewController == sheet);
#endif
    }];
}
@end

static void PVExport(UIViewController *owner, NSURL *file, NSString *text, BOOL picker) {
    UIViewController *host = owner.navigationController ?: owner;
    if (!owner.viewIfLoaded.window) return;
    PVExportSession *previous = objc_getAssociatedObject(host,&PVExportKey);
    if (previous) {
        if (!previous.url || (previous.sheet && host.presentedViewController == previous.sheet)) return;
        [previous releaseSession];
    }
    PVExportSession *session = [PVExportSession new];
    session.owner = owner;
    session.host = host;
    session.scene = owner.view.window.windowScene;
    session.picker = picker;
    objc_setAssociatedObject(host,&PVExportKey,session,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        @autoreleasepool {
            NSURL *url = file;
            NSFileManager *fm = NSFileManager.defaultManager;
            if (text.length) {
                NSURL *folder = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:@"PVLogExports" isDirectory:YES];
                [fm createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
                // Some receivers read after completion. Expire only our own old snapshots.
                for (NSURL *u in [fm contentsOfDirectoryAtURL:folder includingPropertiesForKeys:@[NSURLContentModificationDateKey] options:0 error:nil]) {
                    NSDate *date = nil;
                    if ([u.lastPathComponent hasPrefix:@"PV-"] && [u.pathExtension isEqual:@"txt"] &&
                        [u getResourceValue:&date forKey:NSURLContentModificationDateKey error:nil] &&
                        date.timeIntervalSinceNow < -86400) [fm removeItemAtURL:u error:nil];
                }
                url = [folder URLByAppendingPathComponent:[NSString stringWithFormat:@"PV-%@.txt",NSUUID.UUID.UUIDString]];
                if (![[text dataUsingEncoding:NSUTF8StringEncoding] writeToURL:url
                    options:NSDataWritingAtomic|NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil]) url = nil;
            }
            BOOL valid = url.isFileURL && [fm isReadableFileAtPath:url.path] &&
                [[fm attributesOfItemAtPath:url.path error:nil] fileSize] > 0;
            dispatch_async(dispatch_get_main_queue(),^{
                if (!valid) { [session fail:@"Không đọc được tệp để chia sẻ."]; return; }
                session.url = url;
                [session show:30];
            });
        }
    });
}
void PVShareFile(UIViewController *owner, NSURL *file) { PVExport(owner,file,nil,NO); }
void PVExportLog(UIViewController *owner, NSString *filtered, BOOL saveToFiles) { PVExport(owner,nil,filtered,saveToFiles); }
