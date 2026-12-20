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
+ (void)toast:(NSString *)text;
/// Orange "Zalo PV Business" card on top of Zalo's settings screen.
+ (void)addSettingsCardTo:(UIViewController *)vc;
/// Orange "Zalo PV" button pinned on the Cá nhân tab.
+ (void)addQuickButtonTo:(UIViewController *)vc;
@end

UIColor *PVBizOrange(void);
/// Liquid Glass (iOS 26 UIGlassEffect) behind a control, or a blur on older iOS.
/// `tint` colours the glass; the view's own background is cleared.
FOUNDATION_EXPORT void PVApplyGlass(UIView *view, CGFloat radius, UIColor *tint);
UIViewController *PVBizTop(void);
