// SPDX-License-Identifier: GPL-3.0-or-later
// Shared by the app tweak and the notification extension.
#import <Foundation/Foundation.h>

// Zalo's own promotions, judged by the sender line only, never by what was said.
static inline BOOL PVIsPromoTitle(NSString *title) {
	NSString *t = [title.lowercaseString stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
	if (t.length < 4 || t.length > 16) return NO;
	// News and clips that Media Box pushes on its own.
	if ([@[ @"zalo video", @"báo mới", @"bao moi", @"baomoi", @"zing mp3", @"zing news", @"znews" ] containsObject:t]) return YES;
	unichar first = [t characterAtIndex:0];
	BOOL zed = first == 'z' || first == 0x0225 || first == 0x0291 || first == 0x01B6;
	if ([t hasPrefix:@"zalo "]) t = [t substringFromIndex:5];
	else if (zed) t = [[t substringFromIndex:1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
	else return NO;
	return [@[ @"style", @"sticker", @"stickers", @"business", @"cloud" ] containsObject:t];
}
