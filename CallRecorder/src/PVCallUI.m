#import "PVCallUI.h"
#import "PVRecorder.h"
#import <AVKit/AVKit.h>
#import <AVFoundation/AVFoundation.h>

static UIColor *PVOrange(void) { return [UIColor colorWithRed:1.0 green:0.42 blue:0.07 alpha:1]; }

static UIWindowScene *PVActiveScene(void) {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class] && s.activationState == UISceneActivationStateForegroundActive) return (UIWindowScene *)s;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class]) return (UIWindowScene *)s;
    return nil;
}

static UIViewController *PVTopController(void) {
    UIWindowScene *scene = PVActiveScene();
    UIWindow *key = nil;
    for (UIWindow *w in scene.windows) if (w.isKeyWindow) key = w;
    if (!key) key = scene.windows.firstObject;
    UIViewController *vc = key.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

#pragma mark - List

@interface PVRecordsController : UITableViewController
@end

@implementation PVRecordsController {
    NSArray<PVRecording *> *_items;
}

- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Ghi âm cuộc gọi";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                                           target:self action:@selector(close)];
    self.view.tintColor = PVOrange();
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:PVRecorderDidChange object:nil];
    [self reload];
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)reload { _items = [PVRecorder.shared recordings]; [self.tableView reloadData]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return s == 0 ? 2 : MAX(1, (NSInteger)_items.count); }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return s == 0 ? @"Cài đặt" : @"Bản ghi trên máy"; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) return @"Khi bật, mỗi cuộc gọi Zalo được ghi lại từ lúc kết nối đến lúc cúp máy. Đầu bên kia nghe hai tiếng bíp báo cuộc gọi đang được ghi. Hãy báo cho người nghe và chỉ dùng bản ghi đúng mục đích.";
    return @"Chạm vào bản ghi để nghe, chia sẻ (ví dụ vào PV Sổ khách) hoặc xoá. Bản ghi chỉ nằm trên iPhone này.";
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    c.textLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    c.detailTextLabel.font = [UIFont systemFontOfSize:15];
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    if (ip.section == 0) {
        UISwitch *sw = [UISwitch new];
        sw.onTintColor = PVOrange();
        NSString *key = ip.row == 0 ? PVRecKeyEnabled : PVRecKeyOutgoing;
        sw.on = [NSUserDefaults.standardUserDefaults boolForKey:key];
        sw.tag = ip.row;
        [sw addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
        c.accessoryView = sw;
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        c.textLabel.text = ip.row == 0 ? @"Tự ghi âm cuộc gọi" : @"Ghi cả cuộc gọi đi";
        c.detailTextLabel.text = ip.row == 0 ? @"Bắt đầu khi bấm nghe, dừng khi cúp máy" : @"Tắt để chỉ ghi cuộc gọi đến";
        c.imageView.image = [UIImage systemImageNamed:ip.row == 0 ? @"record.circle.fill" : @"phone.arrow.up.right.fill"];
        c.imageView.tintColor = PVOrange();
        return c;
    }
    if (_items.count == 0) {
        c.textLabel.text = @"Chưa có bản ghi";
        c.detailTextLabel.text = @"Bật công tắc ở trên rồi nghe một cuộc gọi Zalo";
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        return c;
    }
    PVRecording *r = _items[ip.row];
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateFormat = @"dd/MM/yyyy HH:mm";
    int secs = (int)round(r.duration);
    c.textLabel.text = r.name;
    c.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@ · %d:%02d",
                              [r.direction isEqualToString:@"out"] ? @"Gọi đi" : @"Gọi đến",
                              r.date ? [f stringFromDate:r.date] : @"", secs / 60, secs % 60];
    c.imageView.image = [UIImage systemImageNamed:[r.direction isEqualToString:@"out"] ? @"phone.arrow.up.right.fill" : @"phone.arrow.down.left.fill"];
    c.imageView.tintColor = PVOrange();
    c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return c;
}

- (void)toggled:(UISwitch *)sw {
    NSString *key = sw.tag == 0 ? PVRecKeyEnabled : PVRecKeyOutgoing;
    if (sw.tag == 0 && sw.on) {
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Bật tự ghi âm cuộc gọi?"
            message:@"Mọi cuộc gọi Zalo sẽ được ghi lại kèm tiếng bíp báo cho đầu bên kia. Ghi âm và lưu giọng nói của người khác là dữ liệu cá nhân: hãy báo cho họ và không chia sẻ bản ghi khi chưa được đồng ý."
            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:^(UIAlertAction *x) { [sw setOn:NO animated:YES]; }]];
        [a addAction:[UIAlertAction actionWithTitle:@"Bật" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            [NSUserDefaults.standardUserDefaults setBool:YES forKey:key];
            [AVAudioSession.sharedInstance requestRecordPermission:^(BOOL granted) {}];
        }]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
    [NSUserDefaults.standardUserDefaults setBool:sw.on forKey:key];
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section != 1 || _items.count == 0) return;
    PVRecording *r = _items[ip.row];
    UIAlertController *s = [UIAlertController alertControllerWithTitle:r.name message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [s addAction:[UIAlertAction actionWithTitle:@"Nghe" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        AVPlayerViewController *p = [AVPlayerViewController new];
        p.player = [AVPlayer playerWithURL:r.file];
        [self presentViewController:p animated:YES completion:^{ [p.player play]; }];
    }]];
    [s addAction:[UIAlertAction actionWithTitle:@"Chia sẻ" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[ r.file ] applicationActivities:nil];
        share.popoverPresentationController.sourceView = [t cellForRowAtIndexPath:ip];
        [self presentViewController:share animated:YES completion:nil];
    }]];
    [s addAction:[UIAlertAction actionWithTitle:@"Xoá" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        [PVRecorder.shared deleteRecording:r];
    }]];
    [s addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    s.popoverPresentationController.sourceView = [t cellForRowAtIndexPath:ip];
    [self presentViewController:s animated:YES completion:nil];
}
@end

#pragma mark - Recording pill

@interface PVPillWindow : UIWindow
@end
@implementation PVPillWindow
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *v = [super hitTest:p withEvent:e];
    return v == self || v == self.rootViewController.view ? nil : v; // let touches through except on the pill
}
@end

@implementation PVCallUI {
    PVPillWindow *_pill;
    UIButton *_label;
    NSTimer *_tick;
}

+ (instancetype)shared {
    static PVCallUI *u; static dispatch_once_t once;
    dispatch_once(&once, ^{ u = [PVCallUI new]; });
    return u;
}

- (void)start {
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:PVRecorderDidChange object:nil];
}

+ (void)openList {
    UIViewController *top = PVTopController();
    if (!top || ([top isKindOfClass:UINavigationController.class] &&
        [((UINavigationController *)top).viewControllers.firstObject isKindOfClass:PVRecordsController.class])) return;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:[PVRecordsController new]];
    [top presentViewController:nav animated:YES completion:nil];
}

- (void)refresh {
    if (PVRecorder.shared.recording) [self showPill]; else [self hidePill];
}

- (void)showPill {
    if (_pill) return;
    UIWindowScene *scene = PVActiveScene();
    if (!scene) return;
    _pill = [[PVPillWindow alloc] initWithWindowScene:scene];
    _pill.windowLevel = UIWindowLevelAlert + 10;
    _pill.backgroundColor = UIColor.clearColor;
    UIViewController *root = [UIViewController new];
    root.view.backgroundColor = UIColor.clearColor;
    _pill.rootViewController = root;

    _label = [UIButton buttonWithType:UIButtonTypeCustom];
    _label.backgroundColor = [UIColor colorWithRed:0.86 green:0.1 blue:0.1 alpha:0.95];
    _label.layer.cornerRadius = 18;
    _label.titleLabel.font = [UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightBold];
    _label.contentEdgeInsets = UIEdgeInsetsMake(8, 16, 8, 16);
    _label.translatesAutoresizingMaskIntoConstraints = NO;
    [_label addTarget:self action:@selector(pillTapped) forControlEvents:UIControlEventTouchUpInside];
    [root.view addSubview:_label];
    [NSLayoutConstraint activateConstraints:@[
        [_label.centerXAnchor constraintEqualToAnchor:root.view.centerXAnchor],
        [_label.topAnchor constraintEqualToAnchor:root.view.safeAreaLayoutGuide.topAnchor constant:6],
    ]];
    _pill.hidden = NO;
    [self tick];
    _tick = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(tick) userInfo:nil repeats:YES];
}

- (void)tick {
    NSDate *since = PVRecorder.shared.recordingSince;
    int s = since ? (int)-since.timeIntervalSinceNow : 0;
    [_label setTitle:[NSString stringWithFormat:@"●  Đang ghi âm  %d:%02d", s / 60, s % 60] forState:UIControlStateNormal];
}

- (void)hidePill {
    [_tick invalidate]; _tick = nil;
    _pill.hidden = YES; _pill = nil; _label = nil;
}

- (void)pillTapped {
    UIAlertController *s = [UIAlertController alertControllerWithTitle:@"Đang ghi âm cuộc gọi" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [s addAction:[UIAlertAction actionWithTitle:@"Dừng ghi cuộc này" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        [PVRecorder.shared stopCurrent];
    }]];
    [s addAction:[UIAlertAction actionWithTitle:@"Mở danh sách bản ghi" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [PVCallUI openList];
    }]];
    [s addAction:[UIAlertAction actionWithTitle:@"Tiếp tục ghi" style:UIAlertActionStyleCancel handler:nil]];
    s.popoverPresentationController.sourceView = _label;
    [PVTopController() presentViewController:s animated:YES completion:nil];
}
@end
