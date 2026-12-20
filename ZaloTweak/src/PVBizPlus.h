// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version. See the LICENSE file at the root of this repository.

#import <UIKit/UIKit.h>

/// Business tools in the spirit of Zalo Business, kept on this phone only:
/// product catalogue, message to customers by label, working hours for the
/// auto-reply, and sales statistics from Sổ khách.

extern NSString *const PVHoursKeyOn;      // BOOL, default NO: auto-reply only outside working hours
extern NSString *const PVHoursKeyStart;   // minutes after midnight, default 480 (08:00)
extern NSString *const PVHoursKeyEnd;     // minutes after midnight, default 1050 (17:30)
extern NSString *const PVHoursKeyDays;    // [NSCalendar weekday], default Mon–Sat

/// YES when working hours are switched on and now falls inside them.
BOOL PVBizInWorkingHours(void);
/// "08:00–17:30 · T2–T7", or "Tắt".
NSString *PVBizHoursSummary(void);

@interface PVBizPlus : NSObject
+ (void)registerDefaults;
/// Product list. With `picking` (opened from a chat) a tap offers Gửi nhanh / Sao chép.
+ (UIViewController *)catalogControllerPicking:(BOOL)picking;
+ (UIViewController *)broadcastController;
+ (UIViewController *)statsController;
+ (UIViewController *)hoursController;
+ (NSUInteger)productCount;
+ (NSString *)broadcastSummary;
@end
