// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version. See the LICENSE file at the root of this repository.

#import <UIKit/UIKit.h>

/// Screens of Zalo PV Business: Sổ khách, mẫu trả lời nhanh, lịch hẹn,
/// and the floating PV button shown in chat screens.
@interface PVBookUI : NSObject
+ (UIViewController *)customersController;
+ (UIViewController *)templatesControllerPicking:(BOOL)pick;
+ (UIViewController *)appointmentsController;
+ (UIViewController *)controllerForCustomer:(NSMutableDictionary *)c;
/// "Lưu vào Sổ khách" / "Hồ sơ khách" for the chat on screen.
+ (UIViewController *)controllerForCurrentChat;
+ (void)attachFloatButtonTo:(UIViewController *)chat;
+ (void)detachFloatButtonFrom:(UIViewController *)chat;
+ (void)floatButtonMakeRoom;
+ (void)toast:(NSString *)text;
/// Orange "Zalo PV Business" card on top of Zalo's settings screen.
+ (void)addSettingsCardTo:(UIViewController *)vc;
/// Orange "Zalo PV" button pinned on the Cá nhân tab.
+ (void)addQuickButtonTo:(UIViewController *)vc;
@end

FOUNDATION_EXPORT UIColor *PVBizOrange(void);
/// Rounded, tinted background for Zalỏ's own buttons (solid, so the colour and icon always show).
/// `tint` nil leaves the background clear.
FOUNDATION_EXPORT void PVApplyGlass(UIView *view, CGFloat radius, UIColor *tint);
FOUNDATION_EXPORT UIViewController *PVBizTop(void);
/// "350k", "1,2tr", "350.000 đ" → 350000 etc.; NAN when it is not a clear amount.
FOUNDATION_EXPORT double PVParseMoney(NSString *s);

/// Full-screen text editor pushed on a navigation controller.
@interface PVTextEditController : UIViewController
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *hint;
@property (nonatomic, copy) void (^onSave)(NSString *text);
@end

