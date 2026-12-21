// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVStyle.m"

// Standalone, generated media and synthetic state transitions only.
static __weak UIWindow *styleWindow;
UIViewController *PVBizTop(void) { return styleWindow.rootViewController; }
@interface FixtureZaloCallViewController : UIViewController
@end
@implementation FixtureZaloCallViewController
@end
@interface FixtureLine : NSObject
@property(nonatomic,strong) NSUUID *UUID;
@property(nonatomic) BOOL isOutgoing, hasConnected, isOnHold, hasEnded;
@end
@implementation FixtureLine
@end
@interface FixtureLines : NSObject
@property(nonatomic,strong) NSArray *calls;
@end
@implementation FixtureLines
@end

static void styleResult(NSString *status) {
    NSURL *dir = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    [status writeToURL:[dir URLByAppendingPathComponent:@"style-status"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
static void awaitStyle(NSInteger tries, BOOL (^ready)(void), void (^then)(BOOL)) {
    if (ready()) { then(YES); return; }
    if (!tries) { then(NO); return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/10),dispatch_get_main_queue(),^{ awaitStyle(tries-1,ready,then); });
}
#define CHECKSTYLE(cond,detail) if (!(cond)) { styleResult(@"FAIL " detail); return; }
static void exerciseStyle(UIWindow *window) {
    styleWindow = window;
    NSURL *dir = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *wav = [NSBundle.mainBundle URLForResource:@"audio" withExtension:@"wav"];
    NSURL *jpg = [dir URLByAppendingPathComponent:@"fixture.jpg"];
    UIGraphicsImageRenderer *canvas = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(300,140)];
    UIImage *picture = [canvas imageWithActions:^(UIGraphicsImageRendererContext *context){
        [UIColor.systemIndigoColor setFill]; UIRectFill(CGRectMake(0,0,300,140));
        [UIColor.systemOrangeColor setFill]; [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(180,-20,164,164)] fill];
    }];
    [UIImageJPEGRepresentation(picture,.95) writeToURL:jpg atomically:YES];
    for (NSInteger i=0; i<6; i++) {
        CHECKSTYLE(!PVStoreAsset((PVAsset)i,i<3?jpg:wav),@"asset import");
    }
    CHECKSTYLE(PVStoreAsset(PVRingtone,jpg) && PVLoadPlayer(PVLocalAsset(PVRingtone)),@"reject wrong audio without overwriting");
    CHECKSTYLE(PVStoreAsset(PVRingingImage,wav) && PVStylePicture(PVLocalAsset(PVRingingImage),120),@"reject wrong image");
    UITableViewController *page = (id)PVStyleController();
    window.rootViewController = [[UINavigationController alloc] initWithRootViewController:page];
    [window makeKeyAndVisible]; [window layoutIfNeeded];
    CHECKSTYLE(page.tableView.numberOfSections == 5,@"menu");
    FixtureLines *lines = [FixtureLines new];
    FixtureLine *line = [FixtureLine new];
    line.UUID = NSUUID.UUID; lines.calls = @[line];
    CXCallObserver *observer = (id)lines;
    CXCall *call = (id)line;
    PVStyleEngine *e = PVStyleEngine.shared;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults removeObjectForKey:PVStyleActive];
    PVStyleKnownCall(line.UUID,observer);
    CHECKSTYLE(e.phase == PVIdle && !e.player && !e.wall,@"default off");
    [defaults setBool:YES forKey:PVStyleActive];
    [page.tableView reloadData]; [window layoutIfNeeded];
    UIViewController *menu = window.rootViewController;
    UIViewController *voice = [FixtureZaloCallViewController new];
    UIButton *answer = [UIButton buttonWithType:UIButtonTypeSystem];
    answer.frame = CGRectMake(40,110,160,72);
    [voice.view addSubview:answer];
    window.rootViewController = voice;
    [window layoutIfNeeded];
    [e.known removeAllObjects]; PVStyleCallsChanged(observer,call);
    CHECKSTYLE(e.phase == PVIdle,@"unrelated call");
    PVStyleKnownCall(line.UUID,observer);
    awaitStyle(80,^BOOL{ return e.player.isPlaying && e.wall.window; },^(BOOL ok){
        CHECKSTYLE(ok && e.phase == PVIncoming && !e.wall.userInteractionEnabled,@"ring");
        CHECKSTYLE(voice.view.subviews.firstObject == e.wall && [voice.view hitTest:answer.center withEvent:nil] == answer,@"call controls above image");
        line.hasConnected = YES; PVStyleCallsChanged(observer,call);
        CHECKSTYLE(e.phase == PVConnected && !e.player,@"answer stops audio");
        awaitStyle(50,^BOOL{ return e.wall.window != nil; },^(BOOL shown){
            CHECKSTYLE(shown && !e.player,@"talk image");
            line.isOnHold = YES; PVStyleCallsChanged(observer,call);
            CHECKSTYLE(!e.wall && !e.player,@"on hold");
            line.isOnHold = NO; line.hasConnected = NO; line.isOutgoing = YES;
            PVStyleCallsChanged(observer,call);
            awaitStyle(80,^BOOL{ return e.player.isPlaying && e.wall.window; },^(BOOL waiting){
                CHECKSTYLE(waiting && e.phase == PVOutgoing,@"outgoing");
                [e suspend:nil]; CHECKSTYLE(!e.wall && !e.player,@"background");
                [e resume:nil]; CHECKSTYLE(e.phase == PVOutgoing,@"return");
                lines.calls = @[line,[FixtureLine new]]; [e refresh];
                CHECKSTYLE(e.phase == PVIdle && !e.player && !e.wall,@"second call");
                lines.calls = @[line]; [e refresh];
                line.hasEnded = YES; PVStyleCallsChanged(observer,call);
                window.rootViewController = menu;
                [window layoutIfNeeded];
                CHECKSTYLE(!e.known.count && !e.player && !e.wall,@"end");
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/2),dispatch_get_main_queue(),^{
                    CHECKSTYLE(!e.player && !e.wall,@"stale callbacks");
                    UIView *header = page.tableView.tableHeaderView;
                    UIImageView *cover = (id)header.subviews.firstObject;
                    CHECKSTYLE([cover isKindOfClass:UIImageView.class] && cover.image && CGRectGetMinX(cover.frame) >= 15 &&
                               fabs(cover.bounds.size.width + 40 - page.tableView.bounds.size.width) < 2,@"profile cover size");
                    for (UIView *child in header.subviews) {
                        CHECKSTYLE(CGRectContainsRect(header.bounds,child.frame) && child.frame.size.width > 0,@"profile clipping");
                    }
                    UIGraphicsImageRenderer *screen = [[UIGraphicsImageRenderer alloc] initWithBounds:window.bounds];
                    NSData *png = [screen PNGDataWithActions:^(UIGraphicsImageRendererContext *context){
                        [window drawViewHierarchyInRect:window.bounds afterScreenUpdates:YES];
                    }];
                    [png writeToURL:[dir URLByAppendingPathComponent:@"style.png"] atomically:YES];
                    [defaults removeObjectForKey:PVStyleActive];
                    styleResult(@"PASS five tabs, nested profile, wallpaper on/replace/off, detail, Style media, profile geometry, offline UI, opt-in, unrelated, ring, answer, hold, outgoing, background, multiple, end");
                });
            });
        });
    });
}
#undef CHECKSTYLE
