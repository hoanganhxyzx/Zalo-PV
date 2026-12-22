// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Changing between Zalo accounts from a sheet. Zalo keeps the sign-ins and does the
// change itself ("Chuyển tài khoản"); this only lists them and starts it in one tap.
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSUInteger PVAccountCount(void);   // signed in here, the one in use included
FOUNDATION_EXPORT void PVAccountsPresent(UIViewController *from);
FOUNDATION_EXPORT void PVAccountsWarm(void);         // fetches the photos before the sheet needs them
