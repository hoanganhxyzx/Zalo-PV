// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVExtras.h"

// Synthetic rows only. This test has no contacts, address book or account.
@interface InboxFixture : UIViewController <UITableViewDataSource>
@property(nonatomic,strong) UITableView *table;
@property(nonatomic,strong) UIView *bar;
@property(nonatomic,strong) UIButton *add;
@end
@implementation InboxFixture
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    _bar = [UIView new];
    [self.view addSubview:_bar];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(50,0,150,48)];
    title.text = @"Tìm kiếm"; title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    [_bar addSubview:title];
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"magnifyingglass"]];
    icon.frame = CGRectMake(20,14,20,20); icon.tintColor = UIColor.labelColor;
    [_bar addSubview:icon];
    for (NSString *name in @[@"qrcode",@"plus"]) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.tintColor = UIColor.labelColor;
        [b setImage:[UIImage systemImageNamed:name] forState:UIControlStateNormal];
        [_bar addSubview:b]; b.tag = [name isEqual:@"plus"] ? 201 : 202;
        if (b.tag == 201) _add = b;
    }
    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _table.dataSource = self; _table.rowHeight = 74;
    _table.separatorStyle = UITableViewCellSeparatorStyleNone;
    [self.view addSubview:_table];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width, y = self.view.safeAreaInsets.top;
    _bar.frame = CGRectMake(0,y,w,48);
    _add.frame = CGRectMake(w-52,2,44,44);
    [_bar viewWithTag:202].frame = CGRectMake(w-96,2,44,44);
    _table.frame = CGRectMake(0,y+53,w,MAX(1,self.view.bounds.size.height-y-53));
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return 24; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"chat"];
    if (!c) {
        c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"chat"];
        UIImageView *icon = [[UIImageView alloc] initWithFrame:CGRectMake(18,14,46,46)];
        icon.tag = 203; icon.clipsToBounds = YES; icon.layer.cornerRadius = 23;
        icon.backgroundColor = UIColor.whiteColor;
        [c.contentView addSubview:icon];
        for (int i=0;i<3;i++) {
            UILabel *l = [[UILabel alloc] initWithFrame:i==2 ? CGRectMake(t.bounds.size.width-81,15,62,17) :
                CGRectMake(76,15+i*23,t.bounds.size.width-160,22)];
            l.tag = 210+i;
            l.textColor = i ? UIColor.secondaryLabelColor : UIColor.labelColor;
            l.font = [UIFont systemFontOfSize:i==2?12:i?14:16 weight:i?UIFontWeightRegular:UIFontWeightSemibold];
            if (i==2) l.textAlignment = NSTextAlignmentRight;
            [c.contentView addSubview:l];
        }
    }
    NSUInteger n = ip.row%5;
    NSArray *fills = @[UIColor.systemTealColor,UIColor.systemIndigoColor,UIColor.systemOrangeColor,UIColor.systemPinkColor,UIColor.systemGreenColor];
    UIImageView *icon = [c.contentView viewWithTag:203];
    icon.image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(46,46)] imageWithActions:^(UIGraphicsImageRendererContext *ctx){
        [fills[n] setFill]; UIRectFill(CGRectMake(0,0,46,46));
        NSString *letters = @[@"HN",@"MT",@"NL",@"TH",@"HP"][n];
        [letters drawAtPoint:CGPointMake(10,13) withAttributes:@{NSFontAttributeName:[UIFont boldSystemFontOfSize:16],NSForegroundColorAttributeName:UIColor.whiteColor}];
    }];
    ((UILabel *)[c.contentView viewWithTag:210]).text = @[@"Hội nhiếp ảnh",@"Minh Thư",@"Nhóm làm việc",@"Thanh Hà",@"Hải Phong"][n];
    ((UILabel *)[c.contentView viewWithTag:211]).text = @[@"Hẹn gặp vào cuối tuần",@"Mình nhận được rồi",@"Lịch họp tuần tới",@"Cảm ơn bạn nhé",@"Đã gửi một ảnh"][n];
    ((UILabel *)[c.contentView viewWithTag:212]).text = @[@"09:15",@"08:30",@"1 giờ",@"2 giờ",@"Hôm qua"][n];
    return c;
}
@end

static int panelsIn(UIView *v) {
    int n = 0;
    for (UIView *sub in v.subviews) if ([sub isKindOfClass:NSClassFromString(@"PVPane")]) n++;
    return n;
}
static void inboxSnapshot(UIWindow *w, NSString *name) {
    NSURL *docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSData *data = [[[UIGraphicsImageRenderer alloc] initWithBounds:w.bounds] PNGDataWithActions:^(UIGraphicsImageRendererContext *c){
        [w drawViewHierarchyInRect:w.bounds afterScreenUpdates:YES];
    }];
    [data writeToURL:[docs URLByAppendingPathComponent:name] atomically:YES];
}
static void awaitScreenshot(NSString *mode, int left, dispatch_block_t next) {
    NSURL *docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSString *marker = [NSString stringWithFormat:@"capture-%@",mode];
    if (left == 240) [mode writeToURL:[docs URLByAppendingPathComponent:marker] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    if (!left || [NSFileManager.defaultManager fileExistsAtPath:[docs URLByAppendingPathComponent:[marker stringByAppendingString:@"-done"]].path]) { next(); return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC/20),dispatch_get_main_queue(),^{ awaitScreenshot(mode,left-1,next); });
}
// Reproduce opaque nested section backgrounds and a profile header taller
// than a conversation row. All text and artwork here are generated fixtures.
@interface ProfileFixture : InboxFixture
@property(nonatomic,strong) UIButton *shortcut;
@end
@implementation ProfileFixture
- (void)viewDidLoad {
    [super viewDidLoad];
    self.bar.backgroundColor = UIColor.secondarySystemBackgroundColor;
    [[self.bar viewWithTag:202] removeFromSuperview];
    [self.add setImage:[UIImage systemImageNamed:@"gearshape"] forState:UIControlStateNormal];
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0,0,self.view.bounds.size.width,177)];
    header.backgroundColor = UIColor.systemBackgroundColor;
    UIView *shell = [[UIView alloc] initWithFrame:header.bounds];
    shell.backgroundColor = UIColor.secondarySystemBackgroundColor;
    shell.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    shell.tag = 431;
    [header addSubview:shell];
    UILabel *profile = [[UILabel alloc] initWithFrame:CGRectMake(0,126,header.bounds.size.width,32)];
    profile.text = @"Nguyễn An";
    profile.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    profile.font = [UIFont boldSystemFontOfSize:18];
    profile.textAlignment = NSTextAlignmentCenter;
    [shell addSubview:profile];
    UILabel *avatar = [[UILabel alloc] initWithFrame:CGRectMake((header.bounds.size.width-88)/2,26,88,88)];
    avatar.autoresizingMask = UIViewAutoresizingFlexibleRightMargin|UIViewAutoresizingFlexibleLeftMargin;
    avatar.text = @"NA"; avatar.textColor = UIColor.whiteColor;
    avatar.backgroundColor = UIColor.systemIndigoColor;
    avatar.layer.cornerRadius = 44; avatar.clipsToBounds = YES;
    avatar.textAlignment = NSTextAlignmentCenter; avatar.font = [UIFont boldSystemFontOfSize:30];
    [shell addSubview:avatar];
    self.table.tableHeaderView = header;
    self.table.rowHeight = 71;
    self.shortcut = [UIButton buttonWithType:UIButtonTypeSystem];
    self.shortcut.backgroundColor = UIColor.systemOrangeColor;
    self.shortcut.tintColor = UIColor.whiteColor;
    self.shortcut.layer.cornerRadius = 17;
    [self.shortcut setImage:[UIImage systemImageNamed:@"gearshape.fill"] forState:UIControlStateNormal];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    c.backgroundColor = UIColor.systemBackgroundColor;
    UIView *group = [[UIView alloc] initWithFrame:c.contentView.bounds];
    group.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    group.backgroundColor = UIColor.secondarySystemBackgroundColor;
    [c.contentView addSubview:group];
    UIView *panel = [[UIView alloc] initWithFrame:group.bounds];
    panel.autoresizingMask = group.autoresizingMask; panel.tag = 432;
    panel.layer.backgroundColor = UIColor.systemBackgroundColor.CGColor;
    [group addSubview:panel];
    NSInteger i = ip.row%7;
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@[@"briefcase",@"icloud",@"sparkles",@"folder",@"externaldrive",@"qrcode",@"shield"][i]]];
    icon.contentMode = UIViewContentModeScaleAspectFit; icon.frame = CGRectMake(20,23,24,24);
    [panel addSubview:icon];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(57,14,t.bounds.size.width-85,21)];
    title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    title.text = @[@"zBusiness",@"zCloud",@"zStyle",@"My Documents",@"Dữ liệu trên máy",@"Ví QR",@"Tài khoản và bảo mật"][i];
    [panel addSubview:title];
    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(57,37,t.bounds.size.width-85,18)];
    sub.text = @[@"Quản lý tiện ích doanh nghiệp",@"Lưu trữ trên đám mây",@"Tùy chỉnh trang cá nhân",@"Tài liệu đã lưu",@"Quản lý bộ nhớ",@"Thẻ và mã QR",@"Cài đặt bảo mật"][i];
    sub.font = [UIFont systemFontOfSize:14]; sub.textColor = UIColor.secondaryLabelColor;
    [panel addSubview:sub];
    return c;
}
@end
static void exerciseProfile(UIWindow *window, UITabBarController *tabs, ProfileFixture *me) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setBool:YES forKey:PVInboxGlassKey];
    tabs.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    tabs.selectedIndex = 4;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
        [window layoutIfNeeded]; [me.table layoutIfNeeded];
        PVXApplyAppWallpaper(me);
        PVXPlaceQuickButton(me,me.shortcut);
        UIView *head = me.table.tableHeaderView;
        UITableViewCell *first = me.table.visibleCells.firstObject;
        if (!first || panelsIn(head)!=1 || panelsIn(first.contentView)!=1 || me.shortcut.superview != head) {
            styleResult([NSString stringWithFormat:@"FAIL profile before wallpaper head=%d row=%d",panelsIn(head),panelsIn(first.contentView)]); return;
        }
        [d setBool:YES forKey:@"pvx.appwall"];
        [d setBool:YES forKey:@"pvx.appwalldim"];
        PVXRefreshSurfaces(); PVXApplyAppWallpaper(me);
        UIView *wrapper = [first.contentView viewWithTag:432];
        if (!wrapper || (wrapper.layer.backgroundColor && CGColorGetAlpha(wrapper.layer.backgroundColor)>.01) ||
            ![[head viewWithTag:431].backgroundColor isEqual:UIColor.clearColor] || panelsIn(me.bar)!=2 ||
            panelsIn(head)!=1 || panelsIn(first.contentView)!=1 || !me.table.layer.mask ||
            [head hitTest:me.shortcut.center withEvent:nil] != me.shortcut) {
            styleResult([NSString stringWithFormat:@"FAIL profile applied bar=%d row=%d header=%d mask=%d",panelsIn(me.bar),panelsIn(first.contentView),panelsIn(head),me.table.layer.mask!=nil]); return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
            awaitScreenshot(@"profile",240,^{
                UIImage *replacement = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(90,120)] imageWithActions:^(UIGraphicsImageRendererContext *ctx){
                    [UIColor.systemPinkColor setFill]; UIRectFill(CGRectMake(0,0,90,120));
                }];
                [UIImageJPEGRepresentation(replacement,.9) writeToURL:PVXAppWallURL() atomically:YES];
                UIImage *last = ((UIImageView *)me.view.subviews.firstObject).image;
                PVXRefreshSurfaces();
                if (((UIImageView *)me.view.subviews.firstObject).image == last || panelsIn(head)!=1 || panelsIn(first.contentView)!=1) {
                    styleResult(@"FAIL glass on photo replacement"); return;
                }
                [d setBool:NO forKey:@"pvx.appwall"]; PVXRefreshSurfaces();
                if (panelsIn(head)!=1 || panelsIn(first.contentView)!=1 || panelsIn(me.bar)!=2) {
                    styleResult(@"FAIL glass on wallpaper removal"); return;
                }
                UINavigationController *nav = me.navigationController;
                InboxFixture *detail = [InboxFixture new];
                [nav pushViewController:detail animated:NO];
                [window layoutIfNeeded]; [detail.view layoutIfNeeded]; [detail.table layoutIfNeeded];
                PVXApplyAppWallpaper(detail);
                if (PVXListGlassActive(detail) || PVXHasSearchGlass(detail)) {
                    styleResult(@"FAIL detail page should not get glass"); return;
                }
                [nav popViewControllerAnimated:NO];
                [window layoutIfNeeded]; [me.view layoutIfNeeded];
                UIView *searchWrap = [[UIView alloc] initWithFrame:CGRectMake(8, 2, 180, 40)];
                UIView *cur = searchWrap;
                for (int k = 0; k < 5; k++) {
                    UIView *inner = [[UIView alloc] initWithFrame:cur.bounds];
                    [cur addSubview:inner]; cur = inner;
                }
                UITextField *searchField = [[UITextField alloc] initWithFrame:cur.bounds];
                [cur addSubview:searchField];
                [me.bar addSubview:searchWrap];
                PVXApplyAppWallpaper(me);
                if (!PVXSearchIsEditing(me) || PVXHasSearchGlass(me) || panelsIn(me.bar) != 0) {
                    styleResult([NSString stringWithFormat:@"FAIL search input glass edit=%d has=%d panels=%d",PVXSearchIsEditing(me),PVXHasSearchGlass(me),panelsIn(me.bar)]); return;
                }
                [searchWrap removeFromSuperview];
                [d setBool:NO forKey:PVInboxGlassKey]; PVXRefreshSurfaces();
                if (panelsIn(head) || panelsIn(first.contentView) || ![head.backgroundColor isEqual:UIColor.systemBackgroundColor]) {
                    styleResult(@"FAIL profile restore"); return;
                }
                exerciseStyle(window);
            });
        });
    });
}

static void exerciseInbox(UIWindow *window) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    [prefs setBool:YES forKey:PVInboxGlassKey];
    [prefs setBool:YES forKey:@"pvx.appwall"];
    [prefs setBool:YES forKey:@"pvx.appwalldim"];
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(320,620)] imageWithActions:^(UIGraphicsImageRendererContext *ctx){
        [UIColor.systemIndigoColor setFill]; UIRectFill(CGRectMake(0,0,320,620));
        [UIColor.systemTealColor setFill]; [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-210,100,480,520)] fill];
    }];
    [UIImageJPEGRepresentation(image,.9) writeToURL:PVXAppWallURL() atomically:YES];
    UITabBarController *tabs = [UITabBarController new];
    InboxFixture *inbox = [InboxFixture new];
    inbox.title = @"Tin nhắn";
    inbox.tabBarItem.image = [UIImage systemImageNamed:@"message.fill"];
    ProfileFixture *other = [ProfileFixture new]; other.title = @"Cá nhân";
    other.tabBarItem.image = [UIImage systemImageNamed:@"person"];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:other];
    nav.navigationBarHidden = YES;
    nav.tabBarItem = other.tabBarItem;
    NSMutableArray *pages = [NSMutableArray arrayWithObject:inbox];
    for (NSString *title in @[@"Danh bạ",@"Khám phá",@"Nhật ký"]) {
        InboxFixture *page = [InboxFixture new]; page.title = title;
        page.tabBarItem.image = [UIImage systemImageNamed:@"square.grid.2x2"];
        [pages addObject:page];
    }
    [pages addObject:nav];
    tabs.viewControllers = pages; tabs.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    window.rootViewController = tabs; [window makeKeyAndVisible];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
        [window layoutIfNeeded]; [inbox.table layoutIfNeeded];
        UITableViewCell *cell = inbox.table.visibleCells.firstObject;
        for (int i=1;i<=3;i++) {
            InboxFixture *page = pages[i];
            page.view.frame = inbox.view.frame; [page.view layoutIfNeeded]; [page.table layoutIfNeeded];
            PVXApplyAppWallpaper(page);
            if (!PVXListGlassActive(page) || !PVXHasSearchGlass(page) || ![page.view.subviews.firstObject isKindOfClass:UIImageView.class]) {
                styleResult([NSString stringWithFormat:@"FAIL tab %d",i]); return;
            }
        }
        UIImageView *avatar = [cell.contentView viewWithTag:203];
        UIImage *original = avatar.image;
        UIImage * (^samples)(void) = ^UIImage *{
            return [[[UIGraphicsImageRenderer alloc] initWithSize:avatar.bounds.size] imageWithActions:^(UIGraphicsImageRendererContext *ctx){
                [avatar.layer renderInContext:ctx.CGContext];
            }];
        };
        NSData *before = UIImagePNGRepresentation(samples());
        UIEdgeInsets baseline = inbox.table.contentInset;
        for (int i=0;i<6;i++) { PVXApplyAppWallpaper(inbox); PVXWallList(inbox.table); }
        if (!cell || !original || panelsIn(cell.contentView)!=1 || panelsIn(inbox.bar)!=2 || !PVXListGlassActive(other)) {
            styleResult([NSString stringWithFormat:@"FAIL inbox row=%d bar=%d",panelsIn(cell.contentView),panelsIn(inbox.bar)]); return;
        }
        if ([inbox.bar hitTest:inbox.add.center withEvent:nil]!=inbox.add || avatar.image!=original ||
            ![before isEqual:UIImagePNGRepresentation(samples())] || cell.contentView.subviews.firstObject==avatar ||
            ![inbox.view.subviews.firstObject isKindOfClass:UIImageView.class]) {
            styleResult(@"FAIL avatar / hit area / wallpaper order"); return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
            CGRect bar = [tabs.tabBar convertRect:tabs.tabBar.bounds toView:inbox.table];
            if (CGRectIntersectsRect(bar,inbox.table.bounds) &&
                (!inbox.table.layer.mask || CGRectGetMaxY(inbox.table.layer.mask.frame)>CGRectGetMinY(bar)+1 ||
                 inbox.table.adjustedContentInset.bottom+1 < CGRectGetMaxY(inbox.table.bounds)-CGRectGetMinY(bar))) {
                styleResult(@"FAIL bottom tab overlap"); return;
            }
            inboxSnapshot(window,@"inbox-dark.png");
            awaitScreenshot(@"dark",240,^{
            tabs.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
            [prefs setBool:NO forKey:@"pvx.appwalldim"];
            PVXRefreshSurfaces();
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
                inboxSnapshot(window,@"inbox-light.png");
                awaitScreenshot(@"light",240,^{
                [inbox.table setContentOffset:CGPointMake(0,700) animated:NO];
                [inbox.table layoutIfNeeded]; PVXWallList(inbox.table);
                for (UITableViewCell *row in inbox.table.visibleCells) {
                    if (panelsIn(row.contentView)!=1) { styleResult(@"FAIL reused row count"); return; }
                }
                [prefs setBool:NO forKey:@"pvx.appwall"]; [prefs setBool:NO forKey:PVInboxGlassKey];
                PVXRefreshSurfaces();
                if (inbox.table.layer.mask || !UIEdgeInsetsEqualToEdgeInsets(inbox.table.contentInset,baseline)) {
                    styleResult(@"FAIL restoring safe area"); return;
                }
                if (panelsIn(inbox.bar) || panelsIn(inbox.table.visibleCells.firstObject.contentView) ||
                    [inbox.view.subviews.firstObject isKindOfClass:UIImageView.class]) {
                    styleResult(@"FAIL restoring inbox"); return;
                }
                exerciseProfile(window,tabs,other);
                });
            });
            });
        });
    });
}
