// SPDX-License-Identifier: GPL-3.0-or-later
#import <Foundation/Foundation.h>

// The exported snapshot is an allowlist, never an excerpt of the live log.
static NSString *PVPublicDiagnostics(NSString *raw) {
    NSMutableString *safe = [NSMutableString string];
    NSRegularExpression *stamp = [NSRegularExpression regularExpressionWithPattern:
        @"^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2} [-+][0-9]{4} " options:0 error:nil];
    [raw enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
        if (line.length < 27 || ![stamp firstMatchInString:line options:0 range:NSMakeRange(0,26)]) return;
        NSString *body = [line substringFromIndex:26];
        NSString *event = nil;
        if ([body hasPrefix:@"ZaloPV "] && [body containsString:@" loaded"]) {
            NSString *version = [body componentsSeparatedByString:@" "].count >= 2 ? [body componentsSeparatedByString:@" "][1] : nil;
            if (version.length && version.length <= 12 && [version rangeOfCharacterFromSet:
                [NSCharacterSet characterSetWithCharactersInString:@"0123456789."].invertedSet].location == NSNotFound)
                event = [@"ZaloPV " stringByAppendingString:version];
        } else if ([body hasPrefix:@"album: "]) event = [body isEqualToString:@"album: saved"] ? @"album: saved" : @"album: failed";
        else if ([@[@"clip: preview", @"clip: selected", @"clip: empty", @"clip: player", @"clip: composition", @"clip: file", @"clip: unavailable",
                     @"clip: ambiguous", @"clip: matched", @"clip: unsupported", @"clip: cancelled", @"clip: playlist failed", @"clip: segment failed"] containsObject:body]) event = body;
        else if ([body hasPrefix:@"download: "]) event = ([body containsString:@"(null)"] || [body containsString:@"unavailable"]) ? @"download: unavailable" : @"download: requested";
        else if ([body hasPrefix:@"notify: "]) {
            if ([body hasSuffix:@"shown"] || [body hasSuffix:@"scheduled"]) event = @"notify: scheduled";
            else if ([body hasPrefix:@"notify: present "]) event = body;
            else if ([body isEqualToString:@"notify: delegate wrapped"]) event = body;
                else event = @"notify: error";
        }
        else if ([body isEqualToString:@"push: native request"]) event = body;
        else if ([body hasPrefix:@"push: entitlements "] && body.length < 160) event = body;   // flags and counts only
        else if ([body hasPrefix:@"notify: collapsed "] && body.length < 80) event = body;
        else if ([body hasPrefix:@"record: route="]) {
            NSString *route = [body substringFromIndex:14];
            if ([@[@"speaker", @"receiver", @"headphones", @"bluetooth", @"other"] containsObject:route]) event = body;
        }
        else if ([body hasPrefix:@"push: permission="]) event = [body hasPrefix:@"push: permission=bật "] ? @"push: allowed" : @"push: check settings";
        else if ([body hasPrefix:@"push: token "]) event = [body containsString:@"đã đăng ký"] ? @"push: registered" : @"push: registration error";
        else if ([body hasPrefix:@"app: active"]) event = @"app: active";
        // Compat layer (Zalo's extensions): counts and flags only, never text.
        else if ([body hasPrefix:@"["] && body.length < 220 &&
                 ([body containsString:@"] loaded: "] || [body containsString:@"] push in: "] ||
                  [body containsString:@"] push out "] || [body containsString:@"] push: "])) event = body;
        else if ([body hasPrefix:@"zch: "]) event = [body containsString:@"(none)"] ? @"video: no source" : @"video: event";
        if (event.length) [safe appendFormat:@"%@ %@\n",[line substringToIndex:25],event];
    }];
    if (safe.length > 39000) {
        NSRange cut = [safe rangeOfString:@"\n" options:0 range:NSMakeRange(safe.length-39000,39000)];
        if (cut.location != NSNotFound) [safe deleteCharactersInRange:NSMakeRange(0,NSMaxRange(cut))];
    }
    return safe.copy;
}
