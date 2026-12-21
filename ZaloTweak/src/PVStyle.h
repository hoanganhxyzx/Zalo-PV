// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>
#import <CallKit/CallKit.h>

// Only identifiers already announced by this app are eligible for a theme.
FOUNDATION_EXPORT void PVStyleKnownCall(NSUUID *identifier, CXCallObserver *calls);
FOUNDATION_EXPORT void PVStyleCallsChanged(CXCallObserver *calls, CXCall *changed);
FOUNDATION_EXPORT UIViewController *PVStyleController(void);
FOUNDATION_EXPORT void PVStyleScreenAppeared(UIViewController *vc);

FOUNDATION_EXPORT void PVStyleRememberMe(UIViewController *vc);
FOUNDATION_EXPORT UIView *PVStyleProfileHeader(CGFloat width);
FOUNDATION_EXPORT void PVStyleStopPreview(void);
FOUNDATION_EXPORT void PVStyleStart(void);
FOUNDATION_EXPORT NSURL *PVStyleReplaceSoundURL(NSURL *url);
FOUNDATION_EXPORT NSURL *PVStyleReplaceBundleResource(NSString *name, NSString *ext);
FOUNDATION_EXPORT void PVStylePrepareAudioSessionForRingback(void);

FOUNDATION_EXPORT void PVStyleCallLayout(UIViewController *vc, BOOL leaving);
