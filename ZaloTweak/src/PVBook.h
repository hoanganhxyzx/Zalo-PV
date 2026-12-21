// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version. See the LICENSE file at the root of this repository.

#import <UIKit/UIKit.h>

/// Sổ khách stored inside Zalo (Documents/PVBusiness/book.json).
/// Customers, orders and appointments are plain mutable dictionaries so the
/// file stays readable JSON and can be exported / imported as is.
///
/// Customer keys: id, name, phone, zid (Zalo thread id), tags [string],
/// note, orders [{id,title,amount,status,date}], appts [{id,date,note}],
/// created, updated (seconds since 1970).
extern NSString *const PVBookDidChange;
extern NSString *const PVBizKeyFloatButton;   // BOOL, default YES
extern NSString *const PVBizKeyQuickButton;   // BOOL, default YES: Zalo PV button on Cá nhân + card in Cài đặt
extern NSString *const PVBizQuickButtonChanged;

@interface PVBook : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) NSMutableArray<NSMutableDictionary *> *customers;   // newest first
@property (nonatomic, readonly) NSMutableArray<NSMutableDictionary *> *templates;   // {title,text}
- (NSArray<NSString *> *)allTags;
- (NSArray<NSString *> *)orderStatuses;

- (NSMutableDictionary *)newCustomerNamed:(NSString *)name zid:(NSString *)zid;
- (NSMutableDictionary *)customerForZid:(NSString *)zid;
- (void)removeCustomer:(NSMutableDictionary *)c;
- (void)touch:(NSMutableDictionary *)c;          // stamp updated + save
- (void)save;

/// Upcoming appointments as {customer, appt}, soonest first.
- (NSArray<NSDictionary *> *)upcomingAppointments;
- (void)scheduleReminderFor:(NSDictionary *)appt customer:(NSDictionary *)c;
- (void)cancelReminderFor:(NSDictionary *)appt;

- (NSString *)fill:(NSString *)tmpl name:(NSString *)name;

- (NSURL *)exportFile;                           // writes a dated copy for sharing
- (NSString *)importFromURL:(NSURL *)url;        // nil on success, else error text
@end

/// The Zalo chat screen currently on screen, if any.
@interface PVChat : NSObject
+ (UIViewController *)current;
+ (void)setCurrent:(UIViewController *)vc;
+ (NSString *)threadId;
+ (NSString *)displayName;
+ (BOOL)isGroup;
/// Puts text into the chat's input box. Also copies it. Returns NO if only copied.
+ (BOOL)insertText:(NSString *)text;
@end

FOUNDATION_EXPORT NSString *PVMoney(double v);
FOUNDATION_EXPORT NSString *PVBookFold(NSString *s);   // lowercase, no diacritics
