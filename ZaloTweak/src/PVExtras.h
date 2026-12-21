// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>

/// Riêng tư & giao diện, and Sao lưu: Ghost Mode, a cover in the app switcher,
/// a question before calls, hidden tabs, an accent colour, one chat wallpaper,
/// and a .zip backup of Zalo's data that can be restored after reinstalling.

FOUNDATION_EXPORT void PVXStart(void);               // observers; call once at launch
FOUNDATION_EXPORT void PVXApplyPendingRestore(void); // before Zalo opens its data: puts a restored backup in place

FOUNDATION_EXPORT BOOL PVXGhost(void);               // no "Đã xem", no "Đang nhập"
FOUNDATION_EXPORT BOOL PVXCallConfirm(void);
/// Asks before an outgoing call; `go` runs only after "Gọi".
FOUNDATION_EXPORT void PVXConfirmCall(BOOL video, void (^go)(void));

/// Tabs 1 Danh bạ, 2 Khám phá, 3 Nhật ký (Zalo's own order) that are switched off.
FOUNDATION_EXPORT BOOL PVXTabHidden(NSUInteger zaloIndex);
FOUNDATION_EXPORT NSArray *PVXFilterTabs(NSArray *viewControllers);

/// Zalo's blue swapped for the chosen accent; the same colour when none is chosen.
FOUNDATION_EXPORT BOOL PVXAccentOn(void);
FOUNDATION_EXPORT UIColor *PVXAccentFor(UIColor *c);

FOUNDATION_EXPORT NSString *const PVInboxGlassKey;
FOUNDATION_EXPORT void PVXPlaceQuickButton(UIViewController *vc, UIButton *button);
FOUNDATION_EXPORT BOOL PVXSearchIsEditing(UIViewController *vc);
FOUNDATION_EXPORT BOOL PVXHasSearchGlass(UIViewController *vc);
FOUNDATION_EXPORT BOOL PVXListGlassActive(UIViewController *vc);
FOUNDATION_EXPORT void PVXRefreshSurfaces(void);
FOUNDATION_EXPORT NSURL *PVXWallURL(void);
FOUNDATION_EXPORT NSURL *PVXWallVideoURL(void);
FOUNDATION_EXPORT NSURL *PVXAppWallURL(void);
FOUNDATION_EXPORT NSURL *PVXAppWallVideoURL(void);
FOUNDATION_EXPORT void PVXApplyChatWallpaper(UIViewController *chat);
/// Whole-app wallpaper behind the five tab screens; their lists become see-through.
FOUNDATION_EXPORT void PVXApplyAppWallpaper(UIViewController *vc);
/// Refresh the primary list after scrolling or row reuse.
FOUNDATION_EXPORT void PVXWallList(UIScrollView *sv);
/// Direct cell/header transparency when wallpaper is active (ZaloLiquidGlass technique).
FOUNDATION_EXPORT void PVXMakeCellTransparent(UIView *cell);
FOUNDATION_EXPORT BOOL PVXShouldKeepCellClear(UIView *cell, UIColor *color);
FOUNDATION_EXPORT UIColor *PVXFilterViewBgColor(UIView *v, UIColor *color);

FOUNDATION_EXPORT UIViewController *PVXPrivacyController(void);
FOUNDATION_EXPORT UIViewController *PVXBackupController(void);
