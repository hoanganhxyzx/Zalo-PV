// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>
#import <CallKit/CallKit.h>

// Only identifiers already announced by this app are eligible for a theme.
void PVStyleKnownCall(NSUUID *identifier, CXCallObserver *calls);
void PVStyleCallsChanged(CXCallObserver *calls, CXCall *changed);
UIViewController *PVStyleController(void);

void PVStyleService(UIViewController *owner, BOOL cloud);
void PVStyleRememberMe(UIViewController *vc);
UIView *PVStyleProfileHeader(CGFloat width);
void PVStyleStopPreview(void);
void PVStyleStart(void);
NSURL *PVStyleReplaceSoundURL(NSURL *url);
NSURL *PVStyleReplaceBundleResource(NSString *name, NSString *ext);
