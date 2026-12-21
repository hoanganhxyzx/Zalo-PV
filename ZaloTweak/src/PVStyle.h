// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>
#import <CallKit/CallKit.h>

// Only identifiers already announced by this app are eligible for a theme.
void PVStyleKnownCall(NSUUID *identifier, CXCallObserver *calls);
void PVStyleCallsChanged(CXCallObserver *calls, CXCall *changed);
UIViewController *PVStyleController(void);
FOUNDATION_EXPORT void PVStyleScreenAppeared(UIViewController *vc);

void PVStyleRememberMe(UIViewController *vc);
UIView *PVStyleProfileHeader(CGFloat width);
void PVStyleStopPreview(void);
FOUNDATION_EXPORT void PVStyleStart(void);
FOUNDATION_EXPORT NSURL *PVStyleReplaceSoundURL(NSURL *url);
FOUNDATION_EXPORT NSURL *PVStyleReplaceBundleResource(NSString *name, NSString *ext);
FOUNDATION_EXPORT void PVStylePrepareAudioSessionForRingback(void);

FOUNDATION_EXPORT void PVStyleCallLayout(UIViewController *vc, BOOL leaving);
