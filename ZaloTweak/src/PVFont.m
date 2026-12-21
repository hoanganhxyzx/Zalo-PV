// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version. See the LICENSE file at the root of this repository.

// Đổi phông chữ: Zalo's interface drawn in one of the fonts already on this
// iPhone, on this phone only. Messages are sent as plain text, unchanged; the
// person you write to sees their own font. Only families that hold every
// Vietnamese letter are offered.

#import "PVFont.h"
#import "PVBookUI.h"
#import "PVLog.h"
#import <CoreText/CoreText.h>

NSString *const PVFontKeyFamily = @"pvfont.family";
NSString *const PVFontKeyScale = @"pvfont.scale";

static NSString *gFamily;      // read once per launch: fonts change after a restart
static CGFloat gScale = 1;
static NSCache *gCache;

static BOOL PVCoversVietnamese(NSString *family) {
    NSString *name = [UIFont fontNamesForFamilyName:family].firstObject;
    if (!name) return NO;
    CTFontRef f = CTFontCreateWithName((__bridge CFStringRef)name, 16, NULL);
    if (!f) return NO;
    static NSString *letters = @"ăâđêôơưĂÂĐÊÔƠƯạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ";
    NSUInteger n = letters.length;
    unichar chars[128]; CGGlyph glyphs[128];
    [letters getCharacters:chars range:NSMakeRange(0, MIN(n, 128))];
    BOOL ok = CTFontGetGlyphsForCharacters(f, chars, glyphs, (CFIndex)MIN(n, 128));
    CFRelease(f);
    return ok;
}

NSArray<NSString *> *PVFontFamilies(void) {
    static NSArray *list;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray *out = [NSMutableArray array];
        for (NSString *fam in UIFont.familyNames) {
            if ([fam hasPrefix:@"."] || [fam containsString:@"Emoji"] || [fam containsString:@"Symbol"] || [fam containsString:@"Zapf"]) continue;
            if (PVCoversVietnamese(fam)) [out addObject:fam];
        }
        list = [out sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    });
    return list;
}

NSString *PVFontCurrentName(void) {
    NSString *f = [NSUserDefaults.standardUserDefaults stringForKey:PVFontKeyFamily];
    return f.length ? f : @"Mặc định của Zalo";
}

void PVFontLoad(void) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSString *fam = [d stringForKey:PVFontKeyFamily];
    gFamily = fam.length && [UIFont fontNamesForFamilyName:fam].count ? fam : nil;
    double s = [d doubleForKey:PVFontKeyScale];
    gScale = s >= 0.8 && s <= 1.6 ? s : 1;
    gCache = [NSCache new];
    if (gFamily || gScale != 1) PVLog(@"font: custom");
}

BOOL PVFontActive(void) { return gFamily != nil || gScale != 1; }

/// The same size, weight and slant as Zalo asked for, in the chosen family.
UIFont *PVFontSwap(UIFont *orig) {
    if (!orig || (!gFamily && gScale == 1)) return orig;
    NSDictionary *traits = [orig.fontDescriptor objectForKey:UIFontDescriptorTraitsAttribute];
    CGFloat weight = [traits[UIFontWeightTrait] doubleValue];
    UIFontDescriptorSymbolicTraits sym = orig.fontDescriptor.symbolicTraits;
    CGFloat size = round(orig.pointSize * gScale * 2) / 2;
    NSString *key = [NSString stringWithFormat:@"%.1f|%.2f|%u", size, weight, (unsigned)(sym & (UIFontDescriptorTraitItalic | UIFontDescriptorTraitBold))];
    UIFont *hit = [gCache objectForKey:key];
    if (hit) return hit;
    UIFont *out = nil;
    if (gFamily) {
        UIFontDescriptor *d = [UIFontDescriptor fontDescriptorWithFontAttributes:@{
            UIFontDescriptorFamilyAttribute: gFamily,
            UIFontDescriptorTraitsAttribute: @{ UIFontWeightTrait: @(weight) },
        }];
        if (sym & UIFontDescriptorTraitItalic) d = [d fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitItalic] ?: d;
        out = [UIFont fontWithDescriptor:d size:size];
        // A family without that weight answers with another family: keep Zalo's then.
        if (![out.familyName isEqualToString:gFamily]) out = nil;
    }
    if (!out) out = [orig fontWithSize:size];
    [gCache setObject:out forKey:key];
    return out;
}

#pragma mark - Picker

@interface PVFontController : UITableViewController
@end
@implementation PVFontController { NSArray *_families; }
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Phông chữ";
    self.view.tintColor = PVBizOrange();
    _families = PVFontFamilies();
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return s == 0 ? 5 : (NSInteger)_families.count + 1; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return s == 0 ? @"Cỡ chữ" : @"Kiểu chữ có đủ dấu tiếng Việt"; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return s == 1 ? @"Chỉ đổi chữ hiển thị trong Zalỏ trên máy này. Tin nhắn gửi đi vẫn là chữ thường, người nhận thấy phông của họ. Chọn xong thoát hẳn Zalỏ rồi mở lại." : nil;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if (ip.section == 0) {
        NSArray *labels = @[ @"Như Zalo", @"Lớn hơn một chút", @"Lớn", @"Rất lớn", @"Nhỏ hơn" ];
        NSArray *values = @[ @1.0, @1.12, @1.25, @1.4, @0.9 ];
        double cur = [d doubleForKey:PVFontKeyScale]; if (cur <= 0) cur = 1;
        c.textLabel.text = labels[ip.row];
        c.textLabel.font = [UIFont systemFontOfSize:17 * [values[ip.row] doubleValue] weight:UIFontWeightSemibold];
        c.accessoryType = fabs(cur - [values[ip.row] doubleValue]) < 0.01 ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        return c;
    }
    NSString *fam = ip.row == 0 ? nil : _families[ip.row - 1];
    NSString *cur = [d stringForKey:PVFontKeyFamily];
    c.textLabel.text = fam ?: @"Mặc định của Zalo";
    c.detailTextLabel.text = @"Xin chào, hẹn gặp lại bạn nhé!";
    if (fam) {
        UIFont *f = [UIFont fontWithName:[UIFont fontNamesForFamilyName:fam].firstObject size:19];
        c.textLabel.font = f; c.detailTextLabel.font = [f fontWithSize:16];
    } else c.textLabel.font = [UIFont systemFontOfSize:19 weight:UIFontWeightSemibold];
    c.accessoryType = (fam ? [cur isEqualToString:fam] : !cur.length) ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if (ip.section == 0) [d setDouble:[@[ @1.0, @1.12, @1.25, @1.4, @0.9 ][ip.row] doubleValue] forKey:PVFontKeyScale];
    else if (ip.row == 0) [d removeObjectForKey:PVFontKeyFamily];
    else [d setObject:_families[ip.row - 1] forKey:PVFontKeyFamily];
    [t reloadData];
    [PVBookUI toast:@"Thoát hẳn Zalỏ rồi mở lại để áp dụng"];
}
@end

UIViewController *PVFontPicker(void) { return [PVFontController new]; }
