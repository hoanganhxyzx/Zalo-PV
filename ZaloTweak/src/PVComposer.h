// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSString *const PVComposerGlassKey;
FOUNDATION_EXPORT void PVComposerShow(UIViewController *chat);
FOUNDATION_EXPORT void PVComposerPrepare(UIViewController *chat);
FOUNDATION_EXPORT void PVComposerFieldResized(UIView *field);
FOUNDATION_EXPORT UIColor *PVComposerFilterColor(UIView *view, UIColor *color);
FOUNDATION_EXPORT void PVComposerLayout(UIViewController *chat);
FOUNDATION_EXPORT void PVComposerHide(UIViewController *chat);
FOUNDATION_EXPORT BOOL PVComposerOwnsSurface(UIView *view);
FOUNDATION_EXPORT BOOL PVComposerOverlaps(UIView *button);
/// The upper edge of everything around the message field, in the button's parent; CGFLOAT_MAX if none.
FOUNDATION_EXPORT CGFloat PVComposerTop(UIView *button);
/// The answered message stands above the field while it is shown.
FOUNDATION_EXPORT void PVComposerQuote(UIView *quote);
