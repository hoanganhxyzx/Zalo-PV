// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSString *const PVFontKeyFamily;   // font family name, empty = Zalo's own
FOUNDATION_EXPORT NSString *const PVFontKeyScale;    // 0.9 … 1.4, 1 = Zalo's size
/// Reads the choice once at launch (a change applies after Zalỏ restarts).
FOUNDATION_EXPORT void PVFontLoad(void);
FOUNDATION_EXPORT BOOL PVFontActive(void);
/// Zalo's system font, in the chosen family and size; the same font when nothing is chosen.
FOUNDATION_EXPORT UIFont *PVFontSwap(UIFont *orig);
FOUNDATION_EXPORT NSString *PVFontCurrentName(void);
FOUNDATION_EXPORT NSArray<NSString *> *PVFontFamilies(void);
FOUNDATION_EXPORT UIViewController *PVFontPicker(void);
