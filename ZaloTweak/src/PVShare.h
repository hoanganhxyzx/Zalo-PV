// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>

// Both calls must originate from the visible screen after a user action.
void PVShareFile(UIViewController *owner, NSURL *file);
void PVExportLog(UIViewController *owner, NSString *filtered, BOOL saveToFiles);
