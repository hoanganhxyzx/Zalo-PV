// SPDX-License-Identifier: GPL-3.0-or-later
// ZaloPVCompat — gives a re-signed Zalo and its extensions one shared place
// to keep what Zalo normally keeps in its App Group and keychain group.
//
// Why Zalo needs it: Zalo messages are end-to-end encrypted, and the push for
// a new message is decrypted by Zalo's NotificationServiceExtension with keys
// the app leaves in group.vn.com.vng.zingalo and in a shared keychain group.
// A re-signed build holds neither, so the extension cannot decrypt and the
// notification is lost; the share extension fails the same way when sending a
// file into Zalo. Loaded into the app AND every extension, this points all
// group containers, group defaults suites and foreign keychain groups at the
// ones the signing certificate does grant (see Paths.mm / SecRebinds.xm),
// exactly as Facebook PV does for Facebook.
//
// Adapted from Facebook PV's FBPNotifyBridge (GPL-3.0) by iOSVN, 2026.

#import <Foundation/Foundation.h>
#import <UserNotifications/UserNotifications.h>
#import <objc/runtime.h>

#import "Header.h"

#pragma mark - Shared log

static NSURL *ZCLogFile(void) {
	NSURL *group = getAppGroupPathIfExists();
	if (!group) return nil;
	return [group URLByAppendingPathComponent:@"zalopv-compat.log"];
}

void ZCLog(NSString *format, ...) {
	va_list args;
	va_start(args, format);
	NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
	va_end(args);
	NSURL *file = ZCLogFile();
	if (!file) return;
	static NSDateFormatter *df;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		df = [NSDateFormatter new];
		df.dateFormat = @"yyyy-MM-dd HH:mm:ss";
		df.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
	});
	NSString *who = NSBundle.mainBundle.bundleIdentifier.pathExtension ?: @"?";
	NSString *line = [NSString stringWithFormat:@"%@ +0000 [%@] %@\n", [df stringFromDate:NSDate.date], who, message];
	@synchronized ([NSFileManager class]) {
		NSFileHandle *h = [NSFileHandle fileHandleForWritingToURL:file error:nil];
		if (!h) {
			[line writeToURL:file atomically:NO encoding:NSUTF8StringEncoding error:nil];
			return;
		}
		[h seekToEndOfFile];
		[h writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
		if (h.offsetInFile > 400000) {   // keep it small
			[h closeFile];
			NSData *all = [NSData dataWithContentsOfURL:file];
			[[all subdataWithRange:NSMakeRange(all.length - 200000, 200000)] writeToURL:file atomically:YES];
			return;
		}
		[h closeFile];
	}
}

#pragma mark - App-Group container

@interface NSFileManager (ZPVCompat)
- (NSURL *)zpv_containerURLForSecurityApplicationGroupIdentifier:(NSString *)groupIdentifier;
@end

@implementation NSFileManager (ZPVCompat)
- (NSURL *)zpv_containerURLForSecurityApplicationGroupIdentifier:(NSString *)groupIdentifier {
	if (fbpShouldLeaveAppGroupAlone(groupIdentifier)) {
		return [self zpv_containerURLForSecurityApplicationGroupIdentifier:groupIdentifier];
	}
	if (NSURL *ours = getAppGroupPathIfExists()) {
		NSURL *fake = [ours URLByAppendingPathComponent:groupIdentifier];
		prepareGroupContainer(fake);
		return fake;
	}
	// No App Group on this certificate: a private stand-in so Zalo never gets
	// nil (it shares nothing with the extensions).
	NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
	NSString *fakePath = [[paths lastObject] stringByAppendingPathComponent:groupIdentifier];
	NSURL *fallback = [NSURL fileURLWithPath:fakePath];
	prepareGroupContainer(fallback);
	return fallback;
}
@end

#pragma mark - group-suite NSUserDefaults

@interface NSUserDefaults (ZPVCompat)
- (instancetype)initZPVWithSuiteName:(NSString *)suiteName container:(NSURL *)container;
@end

@implementation NSUserDefaults (ZPVCompat)
- (instancetype)initZPVWithSuiteName:(NSString *)suiteName container:(NSURL *)container {
	if (fbpShouldLeaveAppGroupAlone(suiteName) || ![suiteName hasPrefix:@"group"]) {
		return [self initZPVWithSuiteName:suiteName container:container];
	}
	NSURL *appGroupURL = getAppGroupPathIfExists();
	if (!appGroupURL) return [self initZPVWithSuiteName:suiteName container:container];
	NSURL *custom = [appGroupURL URLByAppendingPathComponent:suiteName];
	if (!prepareDefaultsContainer(custom)) return [self initZPVWithSuiteName:suiteName container:container];
	return [self initZPVWithSuiteName:suiteName container:custom];
}
@end

#pragma mark - Shared delivery marker & counters (NSE <-> app)

static NSURL *ZCStatusFile(void) {
	NSURL *group = getAppGroupPathIfExists();
	if (!group) return nil;
	return [group URLByAppendingPathComponent:@"zalopv-nse-status.plist"];
}

static NSString *ZCMsgIDFromRequest(UNNotificationRequest *request) {
	NSDictionary *info = request.content.userInfo;
	for (NSString *k in @[ @"msgId", @"msg_id", @"globalMsgId", @"global_msg_id", @"messageId", @"id" ]) {
		id v = info[k];
		if ([v isKindOfClass:NSString.class] && ((NSString *)v).length) return (NSString *)v;
		if ([v isKindOfClass:NSNumber.class]) return [(NSNumber *)v stringValue];
	}
	return request.identifier.length ? request.identifier : nil;
}

static BOOL ZCIsGenericText(NSString *body) {
	NSString *t = [body.lowercaseString stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
	return !t.length || [t isEqualToString:@"bạn có tin nhắn mới"] || [t isEqualToString:@"tin nhắn mới"] ||
	       [t isEqualToString:@"new message"] || [t isEqualToString:@"you have a new message"];
}

static NSDictionary *ZCUpdateStatus(void (^mutate)(NSMutableDictionary *d)) {
	NSURL *file = ZCStatusFile();
	if (!file) return nil;
	@synchronized ([NSFileManager class]) {
		NSMutableDictionary *d = [[NSDictionary dictionaryWithContentsOfURL:file] mutableCopy] ?: [NSMutableDictionary dictionary];
		if (mutate) mutate(d);
		d[@"lastGroup"] = file.URLByDeletingLastPathComponent.lastPathComponent ?: @"?";
		NSData *data = [NSPropertyListSerialization dataWithPropertyList:d format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
		if (data) {
			[data writeToURL:file options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil];
		}
		return [d copy];
	}
}

static void ZCRecordPush(NSString *msgId, NSString *text, BOOL generic) {
	ZCUpdateStatus(^(NSMutableDictionary *d) {
		NSTimeInterval now = NSDate.date.timeIntervalSince1970;
		NSMutableDictionary *recent = [d[@"recent"] isKindOfClass:NSDictionary.class]
		    ? [d[@"recent"] mutableCopy] : [NSMutableDictionary dictionary];
		// Prune entries older than 48h and cap at 80 records.
		NSTimeInterval cutoff = now - 48.0 * 3600.0;
		for (NSString *k in recent.allKeys) {
			NSDictionary *entry = recent[k];
			if (![entry isKindOfClass:NSDictionary.class] || [entry[@"ts"] doubleValue] < cutoff) {
				[recent removeObjectForKey:k];
			}
		}
		if (recent.count >= 80) {
			NSArray *sorted = [recent keysSortedByValueUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
				return [a[@"ts"] compare:b[@"ts"]];
			}];
			for (NSUInteger i = 0; i + 79 < sorted.count; i++) [recent removeObjectForKey:sorted[i]];
		}
		if (msgId.length && text.length && !generic) {
			recent[msgId] = @{ @"text": text.length > 180 ? [text substringToIndex:180] : text, @"ts": @(now) };
			d[@"savedWithText"] = @([d[@"savedWithText"] unsignedLongValue] + 1);
		}
		d[@"recent"] = recent;
	});
}

#pragma mark - Never lose a notification

// If Zalo's extension still cannot read a message, it may hand back empty
// content, which iOS then shows as nothing at all. Keep what Apple delivered
// (Zalo's server-side text, e.g. "Bạn có tin nhắn mới") rather than silence.
@interface ZPVNotificationService : NSObject
- (void)zpv_didReceiveNotificationRequest:(UNNotificationRequest *)request
                       withContentHandler:(void (^)(UNNotificationContent *))handler;
- (void)zpv_serviceExtensionTimeWillExpire;
@end

@implementation ZPVNotificationService
- (void)zpv_didReceiveNotificationRequest:(UNNotificationRequest *)request
                       withContentHandler:(void (^)(UNNotificationContent *))handler {
	UNNotificationContent *incoming = request.content;
	NSDate *start = NSDate.date;
	NSString *msgId = ZCMsgIDFromRequest(request);
	BOOL inHasText = incoming.title.length || incoming.body.length;
	ZCUpdateStatus(^(NSMutableDictionary *d) {
		d[@"nseReceived"] = @([d[@"nseReceived"] unsignedLongValue] + 1);
		d[@"nseReceivedAt"] = @(start.timeIntervalSince1970);
		if (msgId.length) d[@"nseWithId"] = @([d[@"nseWithId"] unsignedLongValue] + 1);
		if (inHasText) d[@"nseWithText"] = @([d[@"nseWithText"] unsignedLongValue] + 1);
	});
	ZCLog(@"push in: id=%@ title=%lu body=%lu keys=%lu", msgId ? @"yes" : @"no",
	      (unsigned long)incoming.title.length, (unsigned long)incoming.body.length,
	      (unsigned long)incoming.userInfo.count);
	// Zalo may answer from one thread while the time-out fires on another:
	// only the first answer is passed on.
	NSObject *once = [NSObject new];
	__block BOOL done = NO;
	[self zpv_didReceiveNotificationRequest:request withContentHandler:^(UNNotificationContent *out) {
		@synchronized (once) {
			if (done) return;
			done = YES;
		}
		BOOL empty = !out.title.length && !out.body.length;
		BOOL hadText = incoming.title.length || incoming.body.length;
		BOOL changed = ![out.body isEqualToString:incoming.body ?: @""] || ![out.title isEqualToString:incoming.title ?: @""];
		UNNotificationContent *finalOut = (empty && hadText) ? incoming : out;
		BOOL generic = ZCIsGenericText(finalOut.body);
		ZCUpdateStatus(^(NSMutableDictionary *d) {
			d[@"nseCallbacks"] = @([d[@"nseCallbacks"] unsignedLongValue] + 1);
			if (empty && hadText) d[@"nseEmptyFallback"] = @([d[@"nseEmptyFallback"] unsignedLongValue] + 1);
			if (changed && !empty) d[@"nseRewritten"] = @([d[@"nseRewritten"] unsignedLongValue] + 1);
		});
		ZCRecordPush(msgId, finalOut.body, generic);
		ZCLog(@"push out after %.1fs: %@ generic=%d", -start.timeIntervalSinceNow,
		      empty ? (hadText ? @"EMPTY -> keeping Apple's text" : @"empty (silent push)")
		            : (changed ? @"decrypted / rewritten by Zalo" : @"unchanged"),
		      generic);
		if (handler) handler(finalOut);
	}];
}
- (void)zpv_serviceExtensionTimeWillExpire {
	ZCUpdateStatus(^(NSMutableDictionary *d) {
		d[@"nseTimeouts"] = @([d[@"nseTimeouts"] unsignedLongValue] + 1);
	});
	ZCLog(@"push: Zalo's extension ran out of time");
	[self zpv_serviceExtensionTimeWillExpire];
}
@end

#pragma mark - Install

static BOOL zpvExchange(Class cls, SEL original, SEL replacement) {
	if (!cls) return NO;
	Method a = class_getInstanceMethod(cls, original), b = class_getInstanceMethod(cls, replacement);
	if (!a || !b) return NO;
	method_exchangeImplementations(a, b);
	return YES;
}

static void zpvGraft(Class target, Class donorClass, SEL original, SEL replacement) {
	Method donor = class_getInstanceMethod(donorClass, replacement);
	if (!target || !donor || !class_getInstanceMethod(target, original)) return;
	class_addMethod(target, replacement, method_getImplementation(donor), method_getTypeEncoding(donor));
	zpvExchange(target, original, replacement);
}

__attribute__((constructor)) static void ZPVCompatInit(void) {
	@autoreleasepool {
		if (!fbpClaimProcessOnce("ZPVCompatInstalled")) return;

		BOOL container = zpvExchange(NSFileManager.class,
		                             @selector(containerURLForSecurityApplicationGroupIdentifier:),
		                             @selector(zpv_containerURLForSecurityApplicationGroupIdentifier:));
		BOOL suite = zpvExchange(NSUserDefaults.class, @selector(_initWithSuiteName:container:),
		                         @selector(initZPVWithSuiteName:container:));

		NSDictionary *ext = NSBundle.mainBundle.infoDictionary[@"NSExtension"];
		NSString *point = [ext isKindOfClass:NSDictionary.class] ? ext[@"NSExtensionPointIdentifier"] : nil;
		if ([point isEqualToString:@"com.apple.usernotifications.service"]) {
			NSString *principal = ext[@"NSExtensionPrincipalClass"];
			Class service = principal.length ? NSClassFromString(principal) : Nil;
			zpvGraft(service, ZPVNotificationService.class, @selector(didReceiveNotificationRequest:withContentHandler:),
			         @selector(zpv_didReceiveNotificationRequest:withContentHandler:));
			zpvGraft(service, ZPVNotificationService.class, @selector(serviceExtensionTimeWillExpire),
			         @selector(zpv_serviceExtensionTimeWillExpire));
		}

		NSURL *group = getAppGroupPathIfExists();
		BOOL isNSE = [point isEqualToString:@"com.apple.usernotifications.service"];
		NSDictionary *status = ZCUpdateStatus(^(NSMutableDictionary *d) {
			NSTimeInterval now = NSDate.date.timeIntervalSince1970;
			if (isNSE) {
				d[@"nseLoaded"] = @([d[@"nseLoaded"] unsignedLongValue] + 1);
				d[@"nseLoadedAt"] = @(now);
			} else if (!fbpIsAppExtensionProcess()) {
				d[@"appLaunchedAt"] = @(now);
			}
		});
		ZCLog(@"loaded: original-entitlements=%d appgroup=%@ keychain=%@ container=%d suite=%d grp=%@ nseLoaded=%lu nseRecv=%lu nseCb=%lu saved=%lu",
		      fbpProcessHasOriginalEntitlements(), group ? @"yes" : @"NONE", fbpResolvedAccessGroup() ? @"yes" : @"?",
		      container, suite, group.lastPathComponent ?: @"-",
		      [status[@"nseLoaded"] unsignedLongValue],
		      [status[@"nseReceived"] unsignedLongValue],
		      [status[@"nseCallbacks"] unsignedLongValue],
		      [status[@"savedWithText"] unsignedLongValue]);
		if (!group) NSLog(@"[Zalo PV] this certificate grants no App Group: extensions cannot share Zalo's data");
	}
}
