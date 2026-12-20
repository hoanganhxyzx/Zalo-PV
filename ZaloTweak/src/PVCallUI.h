// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version. See the LICENSE file at the root of this repository.

#import <UIKit/UIKit.h>

/// The red "Đang ghi âm" pill shown during a recorded call, and the
/// "Ghi âm cuộc gọi" screen (settings + recordings list).
@interface PVCallUI : NSObject
+ (instancetype)shared;
- (void)start;
+ (void)openList;
@end

FOUNDATION_EXPORT NSString *PVVersion(void);
/// Shows a share sheet / file exporter in Zalỏ's own window, so Zalo tidying
/// its screens when you come back from another app cannot leave it stuck.
FOUNDATION_EXPORT void PVPresentDetached(UIViewController *vc, UIView *source);
/// Removes an empty, invisible transition layer UIKit sometimes leaves over
/// Zalo after a sheet closes while the app was away (every tap swallowed).
FOUNDATION_EXPORT void PVUnfreezeIfNeeded(void);
