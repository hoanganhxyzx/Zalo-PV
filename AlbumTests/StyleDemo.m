// SPDX-License-Identifier: GPL-3.0-or-later
// Independent preview app. No account, call observation, or network service.
#import "PVStyle.m"

static __weak UIWindow *previewWindow;
UIViewController *PVBizTop(void) { return previewWindow.rootViewController; }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"
@implementation PVBookUI
+ (void)toast:(NSString *)message {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(20,110,previewWindow.bounds.size.width-40,80)];
    label.backgroundColor = UIColor.secondarySystemBackgroundColor;
    label.textColor = UIColor.labelColor;
    label.text = message;
    label.numberOfLines = 3;
    label.textAlignment = NSTextAlignmentCenter;
    label.layer.cornerRadius = 18;
    label.clipsToBounds = YES;
    [previewWindow addSubview:label];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_main_queue(),^{ [label removeFromSuperview]; });
}
@end
#pragma clang diagnostic pop

@interface SampleCall : UIViewController
@property(nonatomic,strong) UISegmentedControl *segments;
@property(nonatomic,strong) UILabel *subtitle;
@property(nonatomic,strong) NSUUID *sample;
@end
@implementation SampleCall
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:.08 green:.105 blue:.19 alpha:1];
    _sample = NSUUID.UUID;
    _segments = [[UISegmentedControl alloc] initWithItems:@[@"Gọi đến",@"Gọi đi",@"Đã kết nối"]];
    _segments.selectedSegmentIndex = 0;
    _segments.selectedSegmentTintColor = UIColor.systemOrangeColor;
    [_segments addTarget:self action:@selector(updateCall) forControlEvents:UIControlEventValueChanged];
    UILabel *avatar = [UILabel new];
    avatar.text = @"PV";
    avatar.font = [UIFont systemFontOfSize:70 weight:UIFontWeightBold];
    avatar.textAlignment = NSTextAlignmentCenter;
    avatar.textColor = UIColor.whiteColor;
    _subtitle = [UILabel new]; _subtitle.textColor = UIColor.whiteColor;
    _subtitle.textAlignment = NSTextAlignmentCenter; _subtitle.numberOfLines = 0;
    UILabel *hint = [UILabel new];
    hint.text = @"Mô phỏng ngoại tuyến\nKhông thực hiện cuộc gọi";
    hint.textColor = UIColor.lightGrayColor;
    hint.textAlignment = NSTextAlignmentCenter; hint.numberOfLines = 0;
    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setTitle:@"Kết thúc xem thử" forState:UIControlStateNormal];
    close.backgroundColor = UIColor.systemRedColor;
    close.tintColor = UIColor.whiteColor;
    close.layer.cornerRadius = 24;
    [close addTarget:self action:@selector(closeDemo) forControlEvents:UIControlEventTouchUpInside];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[avatar,_subtitle,_segments,hint,close]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 24;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:24],
        [stack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-24],
        [close.heightAnchor constraintEqualToConstant:48]
    ]];
}
- (void)updateCall {
    PVPhase phase = (PVPhase)(self.segments.selectedSegmentIndex+1);
    self.subtitle.text = @[@"Có cuộc gọi đến",@"Đang chờ trả lời",@"Đã kết nối"][phase-1];
    [PVStyleEngine.shared show:phase identifier:self.sample window:self.view.window];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated]; [self updateCall];
}
- (void)closeDemo {
    [PVStyleEngine.shared clear];
    [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)viewWillDisappear:(BOOL)animated {
    [PVStyleEngine.shared clear]; [super viewWillDisappear:animated];
}
@end

@interface PreviewApp : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation PreviewApp
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    previewWindow = self.window;
    UIViewController *page = PVStyleController();
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:page];
    [self.window makeKeyAndVisible];
#if TARGET_OS_SIMULATOR
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
        PVThemeController *menu = (id)page;
        if (menu.tableView.numberOfSections != 4) return;
        [menu tableView:menu.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            SampleCall *demo = (id)(menu.navigationController.presentedViewController ?: menu.presentedViewController);
            if (![demo isKindOfClass:SampleCall.class] || PVStyleEngine.shared.phase != PVIncoming) return;
            for (NSInteger i=1; i<=2; i++) {
                demo.segments.selectedSegmentIndex = i;
                [demo updateCall];
                if (PVStyleEngine.shared.phase != i+1) return;
            }
            [demo closeDemo];
            if (PVStyleEngine.shared.phase != PVIdle) return;
            NSURL *docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
            [@"PASS Offline demo UI" writeToURL:[docs URLByAppendingPathComponent:@"demo-status"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        });
    });
#endif
    return YES;
}
@end
void PVShowDemo(UIViewController *owner) {
    SampleCall *page = [SampleCall new];
    page.modalPresentationStyle = UIModalPresentationFullScreen;
    [owner presentViewController:page animated:YES completion:nil];
}
int main(int argc,char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(PreviewApp.class)); }
}
