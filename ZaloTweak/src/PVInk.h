// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>

/// Signs and small words that stay clear over any wallpaper: the colour is worked out
/// from the picture itself and changes with it.
FOUNDATION_EXPORT NSString *const PVInkKey;          // the switch, on by default
FOUNDATION_EXPORT void PVInkUse(UIImage *wallpaper, UITraitCollection *traits, BOOL dimmed);   // nil: off
FOUNDATION_EXPORT BOOL PVInkOn(void);
/// A grey word colour made readable; any other colour comes back as it is.
FOUNDATION_EXPORT UIColor *PVInkWord(UIColor *color);
/// Re-colours the blue and grey signs (and drawn words) inside a glass row.
FOUNDATION_EXPORT void PVInkTree(UIView *row);
FOUNDATION_EXPORT void PVInkLater(UIView *row);
FOUNDATION_EXPORT void PVInkPicture(UIImageView *view);
FOUNDATION_EXPORT void PVInkTabs(UITabBar *bar);
/// The colour a drawn text layer should take, or nil.
FOUNDATION_EXPORT UIColor *PVInkOfLayer(CALayer *layer);
/// The same sign without the round plate painted into the picture; nil when it has none.
FOUNDATION_EXPORT UIImage *PVInkWithoutPlate(UIImage *image);
/// Greys inside the attributed label in this view (a row's second line).
FOUNDATION_EXPORT void PVInkLabel(UIView *view);
FOUNDATION_EXPORT void PVInkWords(UIView *row);
FOUNDATION_EXPORT BOOL PVInkHeading(UIView *content);   // YES when the row is a heading; colours it
/// The grey second lines inside a message ("PDF · 2,7 MB", the words being answered).
FOUNDATION_EXPORT void PVInkBubble(UIView *cell);
FOUNDATION_EXPORT void PVInkLead(UIImageView *view);      // the sign at the start of a settings row
FOUNDATION_EXPORT void PVInkValue(UILabel *label);        // the words at its end
FOUNDATION_EXPORT void PVInkSwitch(CALayer *track);       // the coloured part of a switch that is on
