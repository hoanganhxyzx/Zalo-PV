// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>

/// People and groups Zalo keeps as hidden chats: out of every search while the switch is
/// on, and listed on one page of the mod behind Face ID.
FOUNDATION_EXPORT NSArray *PVHiddenLeftOut(NSArray *results);
FOUNDATION_EXPORT BOOL PVHiddenGone(void);
FOUNDATION_EXPORT void PVHiddenOpenPage(UIViewController *from);
