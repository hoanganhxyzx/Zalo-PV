// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>

/// Sends the sound of a video or audio file as a Zalo voice message.
@interface PVVoice : NSObject
/// NO when this screen cannot send a voice message.
+ (BOOL)canSendFrom:(UIViewController *)chat;
+ (void)offerFrom:(UIViewController *)chat;
@end

/// The file behind a voice message made here, for Zalo's uploader; else nil.
FOUNDATION_EXPORT NSString *PVXVoiceFile(id chat);
