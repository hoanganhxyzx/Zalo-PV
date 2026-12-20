// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVShare.h"

// Present a real activity sheet with a synthetic log. The script switches to
// Settings and back. No activity or recipient is selected.
@interface ShareFixture : UIViewController
@end
@implementation ShareFixture {
    UIButton *_button;
    BOOL _away, _attempted;
    int _stage, _attempts;
}
- (void)mark:(NSString *)text {
    NSURL *dir = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    [text writeToURL:[dir URLByAppendingPathComponent:@"share-status"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSLog(@"share fixture %@", text);
}
- (void)viewDidLoad {
    [super viewDidLoad];
    _button = [UIButton buttonWithType:UIButtonTypeSystem];
    _button.frame = CGRectMake(60,180,200,72);
    [_button setTitle:@"Share test" forState:UIControlStateNormal];
    [self.view addSubview:_button];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(left:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(active:) name:UIApplicationDidBecomeActiveNotification object:nil];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_attempted) return;
    _attempted = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,500*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        NSString *sample = @"2026-12-20 08:20:20 +0000 clip: preview\n2026-12-20 08:20:21 +0000 secret\n";
        PVExportLog(self,PVPublicDiagnostics(sample),NO);
        PVExportLog(self,@"Duplicate",NO);
        [self poll];
    });
}
- (void)left:(NSNotification *)note { if (_stage == 1) { _away = YES; [self mark:@"AWAY"]; } }
- (void)active:(NSNotification *)note {
    if (!_away) return;
    _away = NO; _stage = 2; _attempts = 0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,400*NSEC_PER_MSEC),dispatch_get_main_queue(),^{ [self poll]; });
}
- (BOOL)touchable {
    UIWindow *w = self.view.window;
    CGPoint p = [_button.superview convertPoint:_button.center toView:w];
    UIView *target = [w hitTest:p withEvent:nil];
    return w.isKeyWindow && _button.enabled && (target == _button || [target isDescendantOfView:_button]);
}
- (void)poll {
    UIViewController *presented = self.navigationController.presentedViewController;
    if (++_attempts > 180) { [self mark:[NSString stringWithFormat:@"FAIL at %d, modal %@",_stage,NSStringFromClass(presented.class)]]; return; }
    if ((_stage == 0 || _stage == 3 || _stage == 5) && [presented isKindOfClass:UIActivityViewController.class] &&
        presented.viewIfLoaded.window && !presented.isBeingPresented && !presented.transitionCoordinator) {
        if (!_stage) {
            NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:@"PVLogExports"];
            NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:nil];
            if (files.count != 1 || ![[NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:files.firstObject] encoding:NSUTF8StringEncoding error:nil] isEqual:@"2026-12-20 08:20:20 +0000 clip: preview\n"]) {
                [self mark:@"FAIL snapshot"]; return;
            }
            _stage = 1; [self mark:@"READY"]; return;
        }
        UIActivityViewController *sheet = (UIActivityViewController *)presented;
        if (!sheet.completionWithItemsHandler) { [self mark:@"FAIL missing completion"]; return; }
        BOOL completed = _stage == 5;
        _stage++; _attempts = 0;
        sheet.completionWithItemsHandler(nil,completed,nil,nil);
    } else if ((_stage == 2 || _stage == 4 || _stage == 6) && !presented && [self touchable]) {
        if (_stage == 6) { [self mark:@"PASS real background and return, hit test, file, cancellation, completion, log retry"]; return; }
        if (_stage == 2) PVShareFile(self,[NSBundle.mainBundle URLForResource:@"audio" withExtension:@"wav"]);
        else PVExportLog(self,@"2026-12-20 08:20:20 +0000 clip: preview\n",NO);
        _stage++; _attempts = 0;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{ [self poll]; });
}
@end
