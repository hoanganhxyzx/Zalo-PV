// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVHidden.h"
#import "PVMenu.h"
#import "PVExtras.h"
#import "PVBookUI.h"
#import "PVLog.h"
#import <LocalAuthentication/LocalAuthentication.h>
#import <objc/message.h>

static NSString *const kGone = @"pvx.hiddengone";
static NSUserDefaults *prefs(void) { return NSUserDefaults.standardUserDefaults; }
BOOL PVHiddenGone(void) { return [prefs() boolForKey:kGone]; }

static id ask(id target, NSString *name, id argument) {
    SEL sel = NSSelectorFromString(name);
    if (![target respondsToSelector:sel]) return nil;
    return argument ? ((id (*)(id, SEL, id))objc_msgSend)(target, sel, argument) : ((id (*)(id, SEL))objc_msgSend)(target, sel);
}
static id shared(NSString *type, NSString *name) { return ask(NSClassFromString(type), name, nil); }
static NSString *textOf(id object, NSString *key) {
    id value = [object respondsToSelector:NSSelectorFromString(key)] ? ask(object, key, nil) : nil;
    return [value isKindOfClass:NSString.class] ? value : nil;
}

// What a search found, without the hidden people: contacts, groups, and messages of theirs.
NSArray *PVHiddenLeftOut(NSArray *results) {
    if (!PVHiddenGone() || ![results isKindOfClass:NSArray.class] || !results.count) return results;
    NSMutableArray *left = [NSMutableArray arrayWithCapacity:results.count];
    for (id entry in results) {
        BOOL hidden = NO;
        SEL flag = NSSelectorFromString(@"isFromHiddenChat");
        if ([entry respondsToSelector:flag]) hidden = ((BOOL (*)(id, SEL))objc_msgSend)(entry, flag);
        for (NSString *key in @[ @"userId", @"threadId" ]) {
            if (hidden) break;
            NSString *who = textOf(entry, key);
            if (who.length) hidden = PVXHiddenThread(who.longLongValue, NO) || PVXHiddenThread(who.longLongValue, YES);
        }
        if (!hidden) [left addObject:entry];
    }
    return left.count == results.count ? results : left;
}

#pragma mark - The page

@interface PVHiddenCtl : PVMenuController
@end
@implementation PVHiddenCtl { BOOL _left; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Trò chuyện ẩn";
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(leave) name:UIApplicationDidEnterBackgroundNotification object:nil];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
// Picked up again by someone else, the phone must not still show the names.
- (void)leave { [self.navigationController popToRootViewControllerAnimated:NO]; }

- (PVMenuItem *)toggle:(NSString *)title symbol:(NSString *)symbol detail:(NSString *)detail key:(NSString *)key {
    return [PVMenuItem toggle:title symbol:symbol tone:PVTonePurple detail:detail isOn:^BOOL{ return [prefs() boolForKey:key]; } flip:^(BOOL on) {
        [prefs() setBool:on forKey:key];
        if ([key isEqualToString:@"pvx.calmlens"]) [NSNotificationCenter.defaultCenter postNotificationName:PVXLensNote object:nil];
    }];
}
- (NSArray<PVMenuSection *> *)sections {
    __weak typeof(self) weak = self;
    NSMutableArray<PVMenuItem *> *people = [NSMutableArray array];
    id manager = shared(@"SearchGlobalFlowManager", @"sharedSearchGlobalFlowManager");
    NSArray *all = ask(manager, @"listHiddenChat", nil);
    if ([all isKindOfClass:NSArray.class])
        for (id entry in all.copy) {
            NSString *thread = textOf(entry, @"threadid");
            if (!thread.length) continue;
            BOOL group = PVXHiddenThread(thread.longLongValue, YES) && !PVXHiddenThread(thread.longLongValue, NO);
            NSString *name = nil;
            if (group) name = textOf(ask(shared(@"GroupFlowManager", @"sharedGroupFlowManager"), @"getGroupWithId:", thread), @"getDisplayName");
            else {
                id found = ask(NSClassFromString(@"_TtC8ZACoreUI8ZAUIName"), @"getName:", thread);
                if ([found isKindOfClass:NSString.class]) name = found;
                if (!name.length) name = textOf(ask(shared(@"FriendFlowManager", @"sharedFriendFlowManager"), @"getBuddyEntityFor:", thread), @"displayname");
            }
            if (!name.length) name = group ? @"Nhóm chưa rõ tên" : @"Người chưa rõ tên";
            PVMenuItem *item = [PVMenuItem row:name symbol:group ? @"person.3.fill" : @"person.fill" tone:group ? PVToneTeal : PVToneBlue value:nil tap:^(UIView *from) { [weak choose:name thread:thread group:group]; }];
            [people addObject:item];
        }
    NSMutableArray *page = [NSMutableArray array];
    [page addObject:[PVMenuSection title:@"Khi đang ẩn" style:PVMenuRows items:@[
        [self toggle:@"Giấu hẳn khỏi tìm kiếm" symbol:@"eye.slash.fill" detail:@"Gõ tên, số điện thoại hay mã PIN đều không ra" key:kGone],
        [self toggle:@"Không báo tin nhắn" symbol:@"bell.slash.fill" detail:@"Không hiện thông báo, không kêu" key:@"pvx.hiddenquiet"],
        [self toggle:@"Không báo cuộc gọi" symbol:@"phone.down.fill" detail:@"Không đổ chuông, không hiện màn hình gọi" key:@"pvx.hiddencalls"],
        [self toggle:@"Tắt kính lúp đỏ" symbol:@"magnifyingglass" detail:@"Giữ màu bình thường khi có tin mới" key:@"pvx.calmlens"],
    ] footer:@"Danh bạ của Zalo vốn đã bỏ người bị ẩn. Người gọi vẫn nghe chuông như thường. Tin nhắn và cuộc gọi nhỡ vẫn nằm đủ trong trò chuyện."]];
    if (people.count)
        [page addObject:[PVMenuSection title:[NSString stringWithFormat:@"Đang ẩn (%lu)", (unsigned long)people.count] style:PVMenuRows items:people footer:@"Chạm vào tên để mở trò chuyện hoặc bỏ ẩn."]];
    else
        [page addObject:[PVMenuSection title:@"Đang ẩn" style:PVMenuRows items:@[ [PVMenuItem row:@"Chưa ẩn ai" symbol:@"person.crop.circle.badge.checkmark" tone:PVToneGray value:nil tap:nil] ]
                                     footer:@"Để ẩn một người: vuốt trái trò chuyện của họ, chọn Thêm, rồi Ẩn trò chuyện."]];
    return page;
}
- (void)choose:(NSString *)name thread:(NSString *)thread group:(BOOL)group {
    __weak typeof(self) weak = self;
    PVMenuItem *open = [PVMenuItem row:@"Mở trò chuyện" symbol:@"bubble.left.fill" tone:PVToneBlue value:nil tap:^(UIView *from) { [weak openThread:thread group:group]; }];
    open.detail = @"Zalo hỏi mã PIN như thường lệ";
    PVMenuItem *back = [PVMenuItem row:@"Bỏ ẩn" symbol:@"eye.fill" tone:PVToneOrange value:nil tap:^(UIView *from) { [weak unhide:thread group:group]; }];
    back.detail = @"Hiện lại trong danh sách chat, tìm kiếm và danh bạ";
    PVMenuPresent(self, name, @[ [PVMenuSection title:nil style:PVMenuRows items:@[ open, back ] footer:nil] ]);
}
- (void)openThread:(NSString *)thread group:(BOOL)group {
    UIViewController *host = self.navigationController.presentingViewController;
    void (^go)(void) = ^{
        Class ui = NSClassFromString(@"ChatUIManager");
        SEL sel = NSSelectorFromString(group ? @"navigateToChatGroupViewWithGroupId:" : @"navigateToChatSingleViewWithUserId:");
        if ([ui respondsToSelector:sel]) ((BOOL (*)(id, SEL, id))objc_msgSend)(ui, sel, thread);
        else [PVBookUI toast:@"Không mở được trò chuyện này"];
    };
    if (host) [host dismissViewControllerAnimated:YES completion:go]; else go();
}
- (void)unhide:(NSString *)thread group:(BOOL)group {
    Class helper = NSClassFromString(@"HiddenChatHelper");
    SEL sel = NSSelectorFromString(@"unhideChatWithThreadId:isGroup:completion:");
    if (![helper respondsToSelector:sel]) { [PVBookUI toast:@"Bản Zalo này không bỏ ẩn được từ đây"]; return; }
    __weak typeof(self) weak = self;
    void (^done)(void) = ^{ dispatch_async(dispatch_get_main_queue(), ^{ [weak refresh]; }); };
    ((void (*)(id, SEL, id, BOOL, id))objc_msgSend)(helper, sel, thread, group, done);
    // Zalo takes the name off its list once its server has answered.
    for (NSNumber *wait in @[ @1.2, @3 ])
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weak refresh]; });
}
@end

void PVHiddenOpenPage(UIViewController *from) {
    __weak UIViewController *weak = from;
    void (^open)(void) = ^{ [weak.navigationController pushViewController:[PVHiddenCtl new] animated:YES]; };
    LAContext *lock = [LAContext new];
    // Without a passcode on the phone there is nothing to ask for.
    if (![lock canEvaluatePolicy:LAPolicyDeviceOwnerAuthentication error:nil]) { open(); return; }
    [lock evaluatePolicy:LAPolicyDeviceOwnerAuthentication localizedReason:@"Mở trang Trò chuyện ẩn" reply:^(BOOL yes, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (yes) open(); });
    }];
}
