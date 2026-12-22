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

#import "PVTile.h"
#import "PVFont.h"
#import "PVBookUI.h"
#import "PVLog.h"
#import <CoreText/CoreText.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

NSString *const PVFontKeyFamily = @"pvfont.family";
NSString *const PVFontKeyScale = @"pvfont.scale";
static NSString *const kInstalled = @"pvfont.installed";   // [{family, files:[name]}]

static NSString *gFamily;      // read once per launch: fonts change after a restart
static NSArray<UIFontDescriptor *> *gFileFaces;   // the chosen font's own files, when it was added in Zalỏ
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

/// Zalo also draws text with fonts it ships (Roboto, Inter…) by name. Those
/// text faces follow the choice too; decorative and icon fonts are left alone.
UIFont *PVFontSwapNamed(NSString *name, UIFont *orig) {
    if (!orig || !name.length || (!gFamily && gScale == 1)) return orig;
    static NSArray *text;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ text = @[ @"Roboto", @"Inter", @"Helvetica", @"Arial", @"SFUI", @"SFPro", @"SF-Pro", @".SF", @"OpenSans", @"Open Sans", @"Lato", @"NotoSans", @"Noto Sans" ]; });
    BOOL isText = NO;
    for (NSString *t in text) if ([name hasPrefix:t]) { isText = YES; break; }
    if (!isText) return orig;
    // Already the chosen face (by name only: a font added from a file may share the system's name).
    if (gFamily && !gFileFaces && [orig.familyName isEqualToString:gFamily]) return orig;
    return PVFontSwap(orig);
}

#pragma mark - Fonts added by the user (Google Fonts download or a .ttf/.otf file)

static NSURL *PVFontDir(void) {
    NSURL *docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *d = [docs URLByAppendingPathComponent:@"PVFonts" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:d withIntermediateDirectories:YES attributes:nil error:nil];
    return d;
}
NSArray<NSDictionary *> *PVFontInstalled(void) {
    NSArray *a = [NSUserDefaults.standardUserDefaults arrayForKey:kInstalled];
    return [a isKindOfClass:NSArray.class] ? a : @[];
}
static NSString *PVFamilyOfFile(NSURL *u) {
    NSArray *descs = CFBridgingRelease(CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)u));
    for (id d in descs) {
        NSString *fam = CFBridgingRelease(CTFontDescriptorCopyAttribute((__bridge CTFontDescriptorRef)d, kCTFontFamilyNameAttribute));
        if (fam.length) return fam;
    }
    return nil;
}
static void PVRegister(NSURL *u) {
    CFErrorRef err = NULL;
    if (!CTFontManagerRegisterFontsForURL((__bridge CFURLRef)u, kCTFontManagerScopeProcess, &err) && err) CFRelease(err);   // already registered is fine
}
static void PVRegisterAll(void) {
    for (NSDictionary *f in PVFontInstalled())
        for (NSString *file in f[@"files"])
            if ([file isKindOfClass:NSString.class] && ![file containsString:@"/"]) PVRegister([PVFontDir() URLByAppendingPathComponent:file]);
}
static void PVRemember(NSString *family, NSArray<NSString *> *files) {
    NSMutableArray *all = [NSMutableArray array];
    for (NSDictionary *f in PVFontInstalled()) if (![f[@"family"] isEqual:family]) [all addObject:f];
    [all insertObject:@{ @"family": family, @"files": files } atIndex:0];
    [NSUserDefaults.standardUserDefaults setObject:all forKey:kInstalled];
}
void PVFontRemove(NSString *family) {
    NSMutableArray *all = [NSMutableArray array];
    for (NSDictionary *f in PVFontInstalled()) {
        if (![f[@"family"] isEqual:family]) { [all addObject:f]; continue; }
        for (NSString *file in f[@"files"])
            if ([file isKindOfClass:NSString.class] && ![file containsString:@"/"])
                [NSFileManager.defaultManager removeItemAtURL:[PVFontDir() URLByAppendingPathComponent:file] error:nil];
    }
    [NSUserDefaults.standardUserDefaults setObject:all forKey:kInstalled];
    if ([[NSUserDefaults.standardUserDefaults stringForKey:PVFontKeyFamily] isEqual:family])
        [NSUserDefaults.standardUserDefaults removeObjectForKey:PVFontKeyFamily];
}

/// Copies a font file the user picked into Zalỏ and registers it.
NSString *PVFontImportFile(NSURL *src, NSString **problem) {
    NSString *ext = src.pathExtension.lowercaseString;
    if (![@[ @"ttf", @"otf", @"ttc" ] containsObject:ext]) { if (problem) *problem = @"Chỉ nhận tệp .ttf, .otf hoặc .ttc"; return nil; }
    NSNumber *size = nil; [src getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
    if (size.longLongValue > 30 * 1024 * 1024) { if (problem) *problem = @"Tệp phông quá lớn (trên 30 MB)"; return nil; }
    NSString *name = [NSString stringWithFormat:@"file-%@.%@", NSUUID.UUID.UUIDString, ext];
    NSURL *dst = [PVFontDir() URLByAppendingPathComponent:name];
    if (![NSFileManager.defaultManager copyItemAtURL:src toURL:dst error:nil]) { if (problem) *problem = @"Không chép được tệp"; return nil; }
    NSString *fam = PVFamilyOfFile(dst);
    if (!fam.length) { [NSFileManager.defaultManager removeItemAtURL:dst error:nil]; if (problem) *problem = @"Tệp này không phải phông chữ"; return nil; }
    PVRegister(dst);
    NSMutableArray *files = [NSMutableArray arrayWithObject:name];
    for (NSDictionary *f in PVFontInstalled()) if ([f[@"family"] isEqual:fam]) for (NSString *old in f[@"files"]) if (![files containsObject:old]) [files addObject:old];
    PVRemember(fam, files);
    return fam;
}

static void PVGoogleTry(NSURLSession *session, NSArray *tries, NSUInteger i, NSString *name, NSString *q, void (^finish)(NSString *, NSString *)) {
    if (i >= tries.count) { finish(nil, [NSString stringWithFormat:@"Google Fonts không có phông \"%@\"", name]); return; }
    NSURL *css = [NSURL URLWithString:[NSString stringWithFormat:@"https://fonts.googleapis.com/css2?family=%@&display=swap", tries[i]]];
    [[session dataTaskWithURL:css completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        NSInteger status = [r isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)r).statusCode : 0;
        NSString *text = d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : nil;
        if (e) { finish(nil, @"Không có mạng hoặc Google Fonts không trả lời"); return; }
        if (status != 200 || !text.length) { PVGoogleTry(session, tries, i + 1, name, q, finish); return; }
        NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:@"url\\((https://fonts\\.gstatic\\.com/[A-Za-z0-9_./-]+\\.ttf)\\)" options:0 error:nil];
        NSMutableOrderedSet *urls = [NSMutableOrderedSet orderedSet];
        for (NSTextCheckingResult *m in [rx matchesInString:text options:0 range:NSMakeRange(0, text.length)])
            [urls addObject:[text substringWithRange:[m rangeAtIndex:1]]];
        if (!urls.count || urls.count > 12) { PVGoogleTry(session, tries, i + 1, name, q, finish); return; }
        dispatch_group_t g = dispatch_group_create();
        NSMutableArray *files = [NSMutableArray array];
        for (NSString *u in urls) {
            dispatch_group_enter(g);
            [[session downloadTaskWithURL:[NSURL URLWithString:u] completionHandler:^(NSURL *tmp, NSURLResponse *r2, NSError *e2) {
                NSNumber *len = nil; [tmp getResourceValue:&len forKey:NSURLFileSizeKey error:nil];
                if (tmp && !e2 && len.longLongValue > 1000 && len.longLongValue < 15 * 1024 * 1024) {
                    NSString *fname = [NSString stringWithFormat:@"g-%@-%@.ttf", [q stringByReplacingOccurrencesOfString:@"+" withString:@"_"], NSUUID.UUID.UUIDString];
                    NSURL *dst = [PVFontDir() URLByAppendingPathComponent:fname];
                    if ([NSFileManager.defaultManager moveItemAtURL:tmp toURL:dst error:nil]) @synchronized (files) { [files addObject:fname]; }
                }
                dispatch_group_leave(g);
            }] resume];
        }
        dispatch_group_notify(g, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            NSString *fam = nil;
            for (NSString *f in files) {
                NSURL *u = [PVFontDir() URLByAppendingPathComponent:f];
                fam = fam ?: PVFamilyOfFile(u);
                PVRegister(u);
            }
            if (!files.count || !fam.length) { finish(nil, @"Tải phông không thành công, thử lại sau"); return; }
            for (NSDictionary *old in PVFontInstalled()) if ([old[@"family"] isEqual:fam]) { PVFontRemove(fam); break; }
            PVRemember(fam, files);
            PVLog(@"font: downloaded");
            finish(fam, nil);
        });
    }] resume];
}

/// Google Fonts: the CSS API hands plain TrueType files to a client that does
/// not ask for WOFF; one file per weight. Only fonts.gstatic.com is fetched.
void PVFontDownloadGoogle(NSString *typed, void (^done)(NSString *family, NSString *problem)) {
    NSString *name = [[typed stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
                      stringByReplacingOccurrencesOfString:@"  " withString:@" "];
    void (^finish)(NSString *, NSString *) = ^(NSString *f, NSString *p) { dispatch_async(dispatch_get_main_queue(), ^{ done(f, p); }); };
    if (!name.length || name.length > 60) { finish(nil, @"Nhập tên phông, ví dụ Be Vietnam Pro"); return; }
    NSCharacterSet *bad = [[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 -"] invertedSet];
    if ([name rangeOfCharacterFromSet:bad].location != NSNotFound) { finish(nil, @"Tên phông chỉ gồm chữ không dấu, số và dấu cách"); return; }
    NSString *q = [name stringByReplacingOccurrencesOfString:@" " withString:@"+"];
    NSArray *tries = @[ [q stringByAppendingString:@":wght@300;400;500;600;700;800"], [q stringByAppendingString:@":wght@400;700"], q ];
    NSURLSessionConfiguration *cfg = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    cfg.HTTPAdditionalHeaders = @{ @"User-Agent": @"curl/8.0" };
    cfg.timeoutIntervalForRequest = 20;
    PVGoogleTry([NSURLSession sessionWithConfiguration:cfg], tries, 0, name, q, finish);
}

void PVFontLoad(void) {
    PVRegisterAll();
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSString *fam = [d stringForKey:PVFontKeyFamily];
    gFamily = fam.length && [UIFont fontNamesForFamilyName:fam].count ? fam : nil;
    // A font added in Zalỏ is built from its own files, never looked up by
    // name: files made to replace the system font on a jailbroken phone call
    // themselves ".SF UI", and by name that is Apple's font.
    NSMutableArray *faces = [NSMutableArray array];
    for (NSDictionary *f in PVFontInstalled()) {
        if (![f[@"family"] isEqual:fam]) continue;
        for (NSString *file in f[@"files"]) {
            if (![file isKindOfClass:NSString.class] || [file containsString:@"/"]) continue;
            NSArray *descs = CFBridgingRelease(CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)[PVFontDir() URLByAppendingPathComponent:file]));
            for (id d in descs) [faces addObject:(__bridge UIFontDescriptor *)(__bridge CTFontDescriptorRef)d];
        }
    }
    gFileFaces = faces.count ? faces : nil;
    if (gFileFaces && !gFamily) gFamily = fam;
    double s = [d doubleForKey:PVFontKeyScale];
    gScale = s >= 0.8 && s <= 1.6 ? s : 1;
    gCache = [NSCache new];
    if (gFamily || gScale != 1) PVLog(@"font: custom");
}

BOOL PVFontActive(void) { return gFamily != nil || gScale != 1; }

/// The same size, weight and slant as Zalo asked for, in the chosen family.
/// UIKit weight (-1…1) as a CSS weight (100…900).
static double PVCSSWeight(CGFloat w) {
    if (w <= -0.7) return 100; if (w <= -0.5) return 200; if (w <= -0.2) return 300;
    if (w < 0.15) return 400; if (w < 0.27) return 500; if (w < 0.35) return 600;
    if (w < 0.5) return 700; if (w < 0.6) return 800; return 900;
}
/// A variable font (one file holding every weight) is set to the weight asked
/// for; without this all text came out in its default weight (3.8.1).
static UIFont *PVWithWeight(UIFont *f, CGFloat weight) {
    if (!f) return nil;
    NSArray *axes = CFBridgingRelease(CTFontCopyVariationAxes((__bridge CTFontRef)f));
    for (NSDictionary *ax in axes) {
        if ([ax[(__bridge NSString *)kCTFontVariationAxisIdentifierKey] unsignedIntValue] != 0x77676874) continue;   // 'wght'
        double lo = [ax[(__bridge NSString *)kCTFontVariationAxisMinimumValueKey] doubleValue];
        double hi = [ax[(__bridge NSString *)kCTFontVariationAxisMaximumValueKey] doubleValue];
        double v = MIN(MAX(PVCSSWeight(weight), lo), hi);
        UIFontDescriptor *d = [f.fontDescriptor fontDescriptorByAddingAttributes:@{ (__bridge NSString *)kCTFontVariationAttribute: @{ @(0x77676874): @(v) } }];
        return [UIFont fontWithDescriptor:d size:f.pointSize] ?: f;
    }
    return f;
}
/// The face among the chosen font's own files nearest the weight asked for.
static UIFont *PVFromFiles(CGFloat weight, BOOL italic, CGFloat size) {
    UIFontDescriptor *best = nil; double bestScore = 1e9;
    for (UIFontDescriptor *d in gFileFaces) {
        NSDictionary *t = [d objectForKey:UIFontDescriptorTraitsAttribute];
        double w = [t[UIFontWeightTrait] doubleValue];
        BOOL it = ([t[UIFontSymbolicTrait] unsignedIntValue] & UIFontDescriptorTraitItalic) != 0;
        double score = fabs(w - weight) + (it != italic ? 2 : 0);
        if (score < bestScore) { bestScore = score; best = d; }
    }
    return best ? PVWithWeight([UIFont fontWithDescriptor:best size:size], weight) : nil;
}

static __thread int gSwapDepth;   // building a font may ask UIFont again: never swap inside a swap
UIFont *PVFontSwap(UIFont *orig) {
    if (!orig || (!gFamily && gScale == 1) || gSwapDepth) return orig;
    NSDictionary *traits = [orig.fontDescriptor objectForKey:UIFontDescriptorTraitsAttribute];
    CGFloat weight = [traits[UIFontWeightTrait] doubleValue];
    UIFontDescriptorSymbolicTraits sym = orig.fontDescriptor.symbolicTraits;
    CGFloat size = round(orig.pointSize * gScale * 2) / 2;
    NSString *key = [NSString stringWithFormat:@"%.1f|%.2f|%u", size, weight, (unsigned)(sym & (UIFontDescriptorTraitItalic | UIFontDescriptorTraitBold))];
    UIFont *hit = [gCache objectForKey:key];
    if (hit) return hit;
    gSwapDepth++;
    UIFont *out = nil;
    if (gFileFaces) {
        out = PVFromFiles(weight, (sym & UIFontDescriptorTraitItalic) != 0, size);
    } else if (gFamily) {
        UIFontDescriptor *d = [UIFontDescriptor fontDescriptorWithFontAttributes:@{
            UIFontDescriptorFamilyAttribute: gFamily,
            UIFontDescriptorTraitsAttribute: @{ UIFontWeightTrait: @(weight) },
        }];
        if (sym & UIFontDescriptorTraitItalic) d = [d fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitItalic] ?: d;
        out = [UIFont fontWithDescriptor:d size:size];
        // A family without that weight answers with another family: keep Zalo's then.
        if (![out.familyName isEqualToString:gFamily]) out = nil;
        else out = PVWithWeight(out, weight);
    }
    if (!out) out = [orig fontWithSize:size];
    gSwapDepth--;
    if (out) [gCache setObject:out forKey:key];
    return out ?: orig;
}

#pragma mark - Picker

/// Free Google Fonts (SIL Open Font License) with full Vietnamese, fetched on first use.
static NSArray<NSString *> *PVGoogleCurated(void) {
    return @[ @"Be Vietnam Pro", @"Inter", @"Roboto", @"Open Sans", @"Noto Sans", @"Nunito", @"Quicksand", @"Lexend",
              @"Montserrat", @"Mulish", @"Lora", @"Playfair Display", @"Merriweather", @"Patrick Hand", @"Dancing Script" ];
}
static BOOL PVHasFamily(NSString *fam) { return [UIFont fontNamesForFamilyName:fam].count > 0; }

@interface PVFontController : UITableViewController <UIDocumentPickerDelegate>
@end
@implementation PVFontController { NSArray *_system; NSString *_busy; }
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Phông chữ";
    self.view.tintColor = PVBizOrange();
    NSMutableArray *sys = [NSMutableArray array];
    NSSet *mine = [NSSet setWithArray:[PVFontInstalled() valueForKey:@"family"]];
    for (NSString *f in PVFontFamilies()) if (![mine containsObject:f] && ![PVGoogleCurated() containsObject:f]) [sys addObject:f];
    _system = sys;
}
- (NSArray *)mine { return [PVFontInstalled() valueForKey:@"family"]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 4; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    return s == 0 ? 5 : s == 1 ? (NSInteger)self.mine.count + 3 : s == 2 ? (NSInteger)PVGoogleCurated().count : (NSInteger)_system.count;
}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    return @[ @"Cỡ chữ", @"Phông của bạn", @"Phông đẹp miễn phí (Google Fonts)", @"Phông có sẵn trong iPhone" ][s];
}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 1) return @"Gõ đúng tên một phông trên fonts.google.com, hoặc thêm tệp .ttf/.otf bạn có. Vuốt sang trái để xoá phông đã thêm.";
    if (s == 2) return @"Chạm để tải (khoảng 1 MB) và dùng. Các phông này miễn phí theo giấy phép SIL Open Font License.";
    if (s == 3) return @"Chỉ đổi chữ hiển thị trong Zalỏ trên máy này: toàn bộ chữ giao diện và tin nhắn bạn đọc. Tin gửi đi vẫn là chữ thường. Chọn xong thoát hẳn Zalỏ rồi mở lại.";
    return nil;
}
- (UITableViewCell *)fontCell:(NSString *)fam current:(NSString *)cur note:(NSString *)note {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    c.textLabel.text = fam;
    BOOL have = PVHasFamily(fam);
    UIFont *f = have ? [UIFont fontWithDescriptor:[UIFontDescriptor fontDescriptorWithFontAttributes:@{ UIFontDescriptorFamilyAttribute: fam }] size:19] : nil;
    c.textLabel.font = f ?: [UIFont systemFontOfSize:19 weight:UIFontWeightSemibold];
    c.detailTextLabel.text = note ?: (have ? @"Xin chào, hẹn gặp lại bạn nhé!" : @"Chạm để tải về");
    c.detailTextLabel.font = f ? [f fontWithSize:16] : [UIFont systemFontOfSize:15];
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    c.accessoryType = [cur isEqualToString:fam] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    if ([_busy isEqualToString:fam]) {
        UIActivityIndicatorView *spin = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [spin startAnimating]; c.accessoryView = spin;
        c.detailTextLabel.text = @"Đang tải…";
    }
    return c;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    NSString *cur = [d stringForKey:PVFontKeyFamily] ?: @"";
    if (ip.section == 0) {
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        NSArray *labels = @[ @"Như Zalo", @"Lớn hơn một chút", @"Lớn", @"Rất lớn", @"Nhỏ hơn" ];
        NSArray *values = @[ @1.0, @1.12, @1.25, @1.4, @0.9 ];
        double now = [d doubleForKey:PVFontKeyScale]; if (now <= 0) now = 1;
        c.textLabel.text = labels[ip.row];
        c.textLabel.font = [UIFont systemFontOfSize:17 * [values[ip.row] doubleValue] weight:UIFontWeightSemibold];
        c.accessoryType = fabs(now - [values[ip.row] doubleValue]) < 0.01 ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        return c;
    }
    if (ip.section == 1) {
        NSArray *mine = self.mine;
        if (ip.row == 0) {
            UITableViewCell *c = [self fontCell:@"Mặc định của Zalo" current:(cur.length ? @"" : @"Mặc định của Zalo") note:@"Phông gốc của Zalo"];
            c.textLabel.font = [UIFont systemFontOfSize:19 weight:UIFontWeightSemibold];
            return c;
        }
        if (ip.row <= (NSInteger)mine.count) return [self fontCell:mine[ip.row - 1] current:cur note:nil];
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        BOOL typed = ip.row == (NSInteger)mine.count + 1;
        c.textLabel.text = typed ? @"Nhập tên phông Google Fonts…" : @"Thêm tệp phông (.ttf, .otf)…";
        c.textLabel.textColor = PVBizOrange();
        c.textLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
        c.detailTextLabel.text = typed ? @"Ví dụ: Be Vietnam Pro, Signika, Comfortaa" : @"Chọn từ ứng dụng Tệp";
        c.imageView.image = PVTile(typed ? @"character.cursor.ibeam" : @"doc.badge.plus");
        if (typed && _busy && ![PVGoogleCurated() containsObject:_busy] && ![mine containsObject:_busy]) {
            UIActivityIndicatorView *spin = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
            [spin startAnimating]; c.accessoryView = spin;
            c.detailTextLabel.text = [NSString stringWithFormat:@"Đang tải %@…", _busy];
        }
        return c;
    }
    if (ip.section == 2) {
        NSString *fam = PVGoogleCurated()[ip.row];
        return [self fontCell:fam current:cur note:[self.mine containsObject:fam] ? @"Xin chào, hẹn gặp lại bạn nhé!" : @"Chạm để tải về"];
    }
    return [self fontCell:_system[ip.row] current:cur note:nil];
}
- (void)choose:(NSString *)fam {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if (fam) [d setObject:fam forKey:PVFontKeyFamily]; else [d removeObjectForKey:PVFontKeyFamily];
    [self.tableView reloadData];
    [PVBookUI toast:@"Thoát hẳn Zalỏ rồi mở lại để đổi toàn bộ chữ"];
}
- (void)download:(NSString *)name {
    if (_busy) { [PVBookUI toast:@"Đang tải một phông khác, chờ chút"]; return; }
    _busy = name;
    [self.tableView reloadData];
    PVFontDownloadGoogle(name, ^(NSString *family, NSString *problem) {
        self->_busy = nil;
        if (family) [self choose:family];
        else { [self.tableView reloadData]; [PVBookUI toast:problem ?: @"Không tải được"]; }
    });
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if (ip.section == 0) {
        [d setDouble:[@[ @1.0, @1.12, @1.25, @1.4, @0.9 ][ip.row] doubleValue] forKey:PVFontKeyScale];
        [t reloadData];
        [PVBookUI toast:@"Thoát hẳn Zalỏ rồi mở lại để áp dụng"];
        return;
    }
    if (ip.section == 1) {
        NSArray *mine = self.mine;
        if (ip.row == 0) { [self choose:nil]; return; }
        if (ip.row <= (NSInteger)mine.count) { [self choose:mine[ip.row - 1]]; return; }
        if (ip.row == (NSInteger)mine.count + 1) {
            UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Tên phông Google Fonts"
                message:@"Gõ đúng tên như trên fonts.google.com, nên chọn phông có tiếng Việt." preferredStyle:UIAlertControllerStyleAlert];
            [a addTextFieldWithConfigurationHandler:^(UITextField *f) { f.placeholder = @"Be Vietnam Pro"; f.autocapitalizationType = UITextAutocapitalizationTypeWords; f.font = [UIFont systemFontOfSize:18]; }];
            [a addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];
            [a addAction:[UIAlertAction actionWithTitle:@"Tải và dùng" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
                [self download:a.textFields.firstObject.text ?: @""];
            }]];
            [self presentViewController:a animated:YES completion:nil];
            return;
        }
        UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[ [UTType typeWithIdentifier:@"public.font"] ?: UTTypeData ] asCopy:YES];
        p.delegate = self;
        p.allowsMultipleSelection = NO;
        [self presentViewController:p animated:YES completion:nil];
        return;
    }
    NSString *fam = ip.section == 2 ? PVGoogleCurated()[ip.row] : _system[ip.row];
    // A Google font is used once Zalỏ has all its weights (Zalo ships only some of Roboto's, for one).
    if (ip.section == 3 || [self.mine containsObject:fam]) [self choose:fam]; else [self download:fam];
}
- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *u = urls.firstObject;
    if (!u) return;
    BOOL scoped = [u startAccessingSecurityScopedResource];
    NSString *problem = nil;
    NSString *fam = PVFontImportFile(u, &problem);
    if (scoped) [u stopAccessingSecurityScopedResource];
    if (fam) [self choose:fam]; else [PVBookUI toast:problem ?: @"Không thêm được phông"];
}
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)ip { return ip.section == 1 && ip.row >= 1 && ip.row <= (NSInteger)self.mine.count; }
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)st forRowAtIndexPath:(NSIndexPath *)ip {
    if (st != UITableViewCellEditingStyleDelete || ![self tableView:t canEditRowAtIndexPath:ip]) return;
    PVFontRemove(self.mine[ip.row - 1]);
    [t reloadData];
}
@end

UIViewController *PVFontPicker(void) { return [PVFontController new]; }
