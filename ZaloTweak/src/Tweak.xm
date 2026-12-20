%config(generator=internal);

// PV Call Recorder for Zalo: records a Zalo call from the moment it connects to
// hang-up, when the user has turned it on. Open the screen with a three-finger
// double tap anywhere in Zalo.

#import <UIKit/UIKit.h>
#import <CallKit/CallKit.h>
#import <objc/runtime.h>
#import "PVRecorder.h"
#import "PVCallUI.h"
#import "PVAutoReply.h"
#import "PVBook.h"
#import "PVBookUI.h"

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

%hook InsertDataChatProcessor
- (void)preInsertChatWithIncomingChatData:(id)data chatEntity:(id)chat receiveMessage:(id)receive {
    %orig;
    [PVAutoReply.shared incomingChat:chat];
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

static BOOL PVIsChatScreen(UIViewController *vc) {
    static Class base; static dispatch_once_t once;
    dispatch_once(&once, ^{ base = NSClassFromString(@"BaseChatTVC"); });
    return base && [vc isKindOfClass:base];
}

%hook UIViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (!PVIsChatScreen(self)) return;
    [PVChat setCurrent:self];
    [PVBookUI attachFloatButtonTo:self];
}
- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    if (PVIsChatScreen(self)) [PVBookUI detachFloatButtonFrom:self];
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (PVIsChatScreen(self) && PVChat.current == self) [PVBookUI attachFloatButtonTo:self];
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
    if ([d boolForKey:@"pvbiz.introduced"]) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        UIWindowScene *scene = nil;
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
            if ([s isKindOfClass:UIWindowScene.class]) scene = (UIWindowScene *)s;
        UIViewController *top = scene.windows.firstObject.rootViewController;
        while (top.presentedViewController) top = top.presentedViewController;
        if (!top) return;
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Zalo PV Business"
            message:@"Trong khung chat có nút tròn màu cam để gửi mẫu trả lời và lưu khách vào Sổ khách. Chạm 2 lần bằng 3 ngón ở bất kỳ đâu để mở menu: Sổ khách, lịch hẹn, ghi âm cuộc gọi, tự trả lời khi vắng."
            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"Mở ngay" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [PVCallUI openList]; }]];
        [a addAction:[UIAlertAction actionWithTitle:@"Để sau" style:UIAlertActionStyleCancel handler:nil]];
        [top presentViewController:a animated:YES completion:nil];
        [d setBool:YES forKey:@"pvbiz.introduced"];
    });
}

%ctor {
    [PVRecorder.shared start];
    [PVCallUI.shared start];
    [PVAutoReply.shared start];
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                                                     queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        PVIntroduceOnce();
    }];
}
