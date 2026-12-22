// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVAccounts.h"
#import "PVBookUI.h"
#import "PVLog.h"
#import "PVMenu.h"
#import <objc/message.h>

static id ask(id target, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    return [target respondsToSelector:sel] ? ((id (*)(id, SEL))objc_msgSend)(target, sel) : nil;
}
static NSString *text(id target, NSString *name) {
    id value = ask(target, name);
    if ([value isKindOfClass:NSNumber.class]) value = [value stringValue];
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}
static NSArray *accounts(void) {
    id list = ask(ask(NSClassFromString(@"StartupFlowManager"), @"sharedStartupFlowManager"), @"getListAccountCanSwitchNow");
    return [list isKindOfClass:NSArray.class] ? list : @[];
}
static NSString *current(void) {
    return text(ask(ask(NSClassFromString(@"ProfileFlowManager"), @"sharedProfileFlowManager"), @"myProfileEntity"), @"userid");
}
NSUInteger PVAccountCount(void) { return accounts().count; }

#pragma mark - Photos

static NSCache<NSString *, UIImage *> *faces(void) {
    static NSCache *cache; static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; });
    return cache;
}
static UIImage *disc(UIImage *photo) {
    CGFloat side = 40;
    CGRect box = CGRectMake(0, 0, side, side);
    return [[[UIGraphicsImageRenderer alloc] initWithSize:box.size] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [[UIBezierPath bezierPathWithOvalInRect:box] addClip];
        CGFloat k = MAX(side / MAX(1, photo.size.width), side / MAX(1, photo.size.height));
        CGSize s = CGSizeMake(photo.size.width * k, photo.size.height * k);
        [photo drawInRect:CGRectMake((side - s.width) / 2, (side - s.height) / 2, s.width, s.height)];
    }];
}
void PVAccountsWarm(void) {
    for (id account in accounts()) {
        NSString *link = text(account, @"avatarurl");
        NSURL *url = link ? [NSURL URLWithString:link] : nil;
        if (![url.scheme isEqualToString:@"https"] || [faces() objectForKey:link]) continue;
        [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            UIImage *photo = data.length && data.length < 4000000 ? [UIImage imageWithData:data] : nil;
            if (photo) [faces() setObject:disc(photo) forKey:link];
        }] resume];
    }
}

#pragma mark - The change

// Zalo's own page. Given an account it starts the change by itself, the way the shortcut
// on the home screen does; it also asks first where messages could be lost.
static void openPage(NSString *zaloId) {
    Class type = NSClassFromString(@"SwitchAccountSettingViewController");
    SEL make = NSSelectorFromString(@"initWithNavigatorURL:query:");
    if (![type instancesRespondToSelector:make]) { [PVBookUI toast:@"Bản Zalo này không có trang chuyển tài khoản"]; return; }
    UIWindow *window = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
        if ([scene isKindOfClass:UIWindowScene.class])
            for (UIWindow *w in ((UIWindowScene *)scene).windows) if (w.isKeyWindow) window = w;
    UIViewController *root = window.rootViewController;
    void (^push)(void) = ^{
        UIViewController *at = root;
        if ([at isKindOfClass:UITabBarController.class]) at = ((UITabBarController *)at).selectedViewController;
        UINavigationController *nav = [at isKindOfClass:UINavigationController.class] ? (id)at : at.navigationController;
        if (!nav) { PVLog(@"accounts: no navigation at %@", NSStringFromClass(at.class)); return; }
        @try {
            id page = ((id (*)(id, SEL, id, id))objc_msgSend)([type alloc], make,
                [NSURL URLWithString:@"ux://SwitchAccountSettingViewController"], zaloId ? @{ @"zaloid": zaloId } : @{});
            if (![page isKindOfClass:UIViewController.class]) return;
            ((UIViewController *)page).hidesBottomBarWhenPushed = YES;
            [nav pushViewController:page animated:YES];
            PVLog(@"accounts: page opened direct=%d", zaloId != nil);
        } @catch (NSException *e) {
            PVLog(@"accounts: failed %@", e.name);
            [PVBookUI toast:@"Không mở được. Vào Cài đặt của Zalo → Chuyển tài khoản"];
        }
    };
    if (root.presentedViewController) [root dismissViewControllerAnimated:YES completion:push];
    else push();
}

void PVAccountsPresent(UIViewController *from) {
    NSString *mine = current();
    NSMutableArray<PVMenuItem *> *rows = [NSMutableArray array];
    for (id account in accounts().reverseObjectEnumerator) {
        NSString *zaloId = text(account, @"zaloid"), *name = text(account, @"displayname") ?: @"Tài khoản Zalo";
        if (!zaloId) continue;
        BOOL using = [zaloId isEqualToString:mine];
        NSString *link = text(account, @"avatarurl");
        PVMenuItem *row = [PVMenuItem row:name symbol:@"person.fill" tone:using ? PVToneGreen : PVToneBlue
                                    value:using ? @"Đang dùng" : nil tap:^(UIView *view) {
            if (using) [PVBookUI toast:@"Đang dùng tài khoản này"];
            else openPage(zaloId);
        }];
        if (link) row.picture = [faces() objectForKey:link];
        row.leaves = !using;
        if (using) [rows insertObject:row atIndex:0]; else [rows addObject:row];
    }
    PVMenuItem *more = [PVMenuItem row:@"Thêm tài khoản, xoá bớt" symbol:@"plus" tone:PVToneOrange value:nil tap:^(UIView *view) { openPage(nil); }];
    NSMutableArray *sections = [NSMutableArray array];
    if (rows.count) [sections addObject:[PVMenuSection title:@"Tài khoản trên máy này" style:PVMenuRows items:rows footer:nil]];
    [sections addObject:[PVMenuSection title:nil style:PVMenuRows items:@[ more ]
        footer:@"Tin nhắn và cuộc gọi chỉ báo cho tài khoản đang dùng. Mở nhanh bảng này: giữ lâu tab Cá nhân."]];
    PVMenuPresent(from ?: PVBizTop(), @"Đổi tài khoản", sections);
}
