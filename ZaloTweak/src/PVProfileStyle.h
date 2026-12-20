// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSString *const PVProfileStyleKey;   // BOOL, default NO: TikTok-style look for your own profile page
/// Called from the profile screen's layout; does nothing unless switched on and the page is yours.
FOUNDATION_EXPORT void PVProfileStyleApply(UIViewController *profile);
