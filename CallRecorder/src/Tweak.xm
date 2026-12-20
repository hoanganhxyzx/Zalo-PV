%config(generator=internal);

// PV Call Recorder for Zalo: records a Zalo call from the moment it connects to
// hang-up, when the user has turned it on. Open the screen with a three-finger
// double tap anywhere in Zalo.

#import <UIKit/UIKit.h>
#import <CallKit/CallKit.h>
#import <objc/runtime.h>
#import "PVRecorder.h"
#import "PVCallUI.h"

static NSString *PVNameFromUpdate(CXCallUpdate *u) {
    if (u.localizedCallerName.length) return u.localizedCallerName;
    if (u.remoteHandle.value.length) return u.remoteHandle.value;
    return nil;
}

%hook CXProvider
- (void)reportNewIncomingCallWithUUID:(NSUUID *)uuid update:(CXCallUpdate *)update completion:(id)completion {
    [PVRecorder.shared noteCall:uuid name:PVNameFromUpdate(update)];
    %orig;
}
- (void)reportCallWithUUID:(NSUUID *)uuid updated:(CXCallUpdate *)update {
    [PVRecorder.shared noteCall:uuid name:PVNameFromUpdate(update)];
    %orig;
}
%end

%hook CXCallController
- (void)requestTransaction:(CXTransaction *)transaction completion:(id)completion {
    for (CXAction *a in transaction.actions) {
        if (![a isKindOfClass:CXStartCallAction.class]) continue;
        CXStartCallAction *s = (CXStartCallAction *)a;
        [PVRecorder.shared noteCall:s.callUUID name:s.contactIdentifier.length ? s.contactIdentifier : s.handle.value];
    }
    %orig;
}
- (void)requestTransactionWithAction:(CXAction *)action completion:(id)completion {
    if ([action isKindOfClass:CXStartCallAction.class]) {
        CXStartCallAction *s = (CXStartCallAction *)action;
        [PVRecorder.shared noteCall:s.callUUID name:s.contactIdentifier.length ? s.contactIdentifier : s.handle.value];
    }
    %orig;
}
%end

@interface PVGestureTarget : NSObject
@end
@implementation PVGestureTarget
+ (void)open:(UITapGestureRecognizer *)g { if (g.state == UIGestureRecognizerStateRecognized) [PVCallUI openList]; }
@end

%hook UIWindow
- (void)becomeKeyWindow {
    %orig;
    static char kAdded;
    if (objc_getAssociatedObject(self, &kAdded)) return;
    UITapGestureRecognizer *g = [[UITapGestureRecognizer alloc] initWithTarget:PVGestureTarget.class action:@selector(open:)];
    g.numberOfTouchesRequired = 3;
    g.numberOfTapsRequired = 2;
    g.cancelsTouchesInView = NO;
    [self addGestureRecognizer:g];
    objc_setAssociatedObject(self, &kAdded, g, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
%end

static void PVIntroduceOnce(void) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if ([d boolForKey:@"pvcr.introduced"]) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        UIWindowScene *scene = nil;
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
            if ([s isKindOfClass:UIWindowScene.class]) scene = (UIWindowScene *)s;
        UIViewController *top = scene.windows.firstObject.rootViewController;
        while (top.presentedViewController) top = top.presentedViewController;
        if (!top) return;
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Ghi âm cuộc gọi"
            message:@"Chạm 2 lần bằng 3 ngón ở bất kỳ đâu trong Zalo để mở mục Ghi âm cuộc gọi, bật tự ghi và xem các bản ghi."
            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"Mở ngay" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [PVCallUI openList]; }]];
        [a addAction:[UIAlertAction actionWithTitle:@"Để sau" style:UIAlertActionStyleCancel handler:nil]];
        [top presentViewController:a animated:YES completion:nil];
        [d setBool:YES forKey:@"pvcr.introduced"];
    });
}

%ctor {
    [PVRecorder.shared start];
    [PVCallUI.shared start];
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                                                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        PVIntroduceOnce();
    }];
}
