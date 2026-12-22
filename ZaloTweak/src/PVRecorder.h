// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version. See the LICENSE file at the root of this repository.

#import <Foundation/Foundation.h>

extern NSString *const PVRecKeyEnabled;   // auto-record calls (default NO)
extern NSString *const PVRecKeyOutgoing;  // include calls you start (default YES)
extern NSString *const PVRecKeyDays;      // delete recordings older than N days (default 30, 0 = never)
extern NSString *const PVRecKeyMaxMB;     // keep at most this many MB, oldest overwritten (default 500)
extern NSString *const PVRecorderDidChange; // posted on main when state or the list changes

@interface PVRecording : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *direction; // "in" or "out"
@property (nonatomic, strong) NSDate *date;
@property (nonatomic) NSTimeInterval duration;
@property (nonatomic, strong) NSURL *file;
@end

@interface PVRecorder : NSObject
+ (instancetype)shared;
- (void)start;                       // installs taps and the call observer
@property (nonatomic, readonly) BOOL recording;
@property (nonatomic, readonly) BOOL heard;   // the call's sound has reached the recorder
@property (nonatomic, readonly) NSDate *recordingSince;
@property (nonatomic, readonly) NSString *currentName;
- (void)noteCall:(NSUUID *)uuid name:(NSString *)name; // CallKit caller name
- (void)stopCurrent;                 // stop this call's recording early (keeps what was captured)
- (NSArray<PVRecording *> *)recordings;
- (void)deleteRecording:(PVRecording *)r;
+ (NSURL *)folder;
/// Applies the age and size limits; safe to call any time.
- (void)tidyRecordings;
/// Bytes the saved recordings take up.
- (unsigned long long)usedBytes;
@end
