// SPDX-License-Identifier: GPL-3.0-or-later
// PVOwnCall — Zalo's calls without iOS's call service. Written for Zalỏ Business by iOSVN.
#import <CallKit/CallKit.h>
/// On a phone where several apps are signed under one name, iOS gives the calls of all of them
/// to the one that registered last, and none are answered once that one withdraws. There Zalo
/// uses the way it has of its own (its call screen, ringing and sound) and registers nothing.
FOUNDATION_EXPORT NSString *const PVOwnCallsKey;
/// YES when that holds now. A call that came by Apple's call push must still go through iOS.
FOUNDATION_EXPORT BOOL PVOwnCalls(void);
FOUNDATION_EXPORT void PVOwnCallPushed(void);
FOUNDATION_EXPORT void PVOwnCallPlacing(void);
/// Zalo sets up a call the own way. Any thread, may be told more than once.
FOUNDATION_EXPORT void PVOwnCallBegins(BOOL group);
FOUNDATION_EXPORT BOOL PVOwnCallPlacedNow(void);   // in the last seconds
/// iOS was not asked to start it: Zalo goes on by itself, the sound is handed to it here.
FOUNDATION_EXPORT void PVOwnCallStarts(void);
FOUNDATION_EXPORT void PVOwnCallFinished(void);
FOUNDATION_EXPORT BOOL PVIsOwnCall(CXCall *call);
/// Lists such a call beside those iOS knows, for recording, ringtone and the rest of Zalỏ.
@interface PVCallObserver : CXCallObserver
@end
