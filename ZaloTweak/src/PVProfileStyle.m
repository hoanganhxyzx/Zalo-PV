// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// This program is free software: you can redistribute it and/or modify it under
// the terms of the GNU General Public License as published by the Free Software
// Foundation, either version 3 of the License, or (at your option) any later
// version. See the LICENSE file at the root of this repository.

// "Trang cá nhân kiểu TikTok": on the user's own profile page only, and only on
// this phone, the cover photo is drawn large behind the name and fades into the
// page, the name is set bigger and the avatar gets a colour ring. Zalo's own
// views are never moved or removed; they are only made see-through, so every
// tap still lands where Zalo put it. Others see the page exactly as before.

#import "PVProfileStyle.h"
#import "PVMedia.h"
#import "PVBookUI.h"
#import "PVLog.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <malloc/malloc.h>

NSString *const PVProfileStyleKey = @"pvbiz.profilestyle";

static char kBackdropKey, kObserverKey, kRingKey, kLoggedKey, kMineKey;

#pragma mark - Reading Zalo's Swift objects safely

static Ivar PVFindIvar(Class c, const char *name) {
    for (; c; c = class_getSuperclass(c)) { Ivar v = class_getInstanceVariable(c, name); if (v) return v; }
    return NULL;
}
static id PVObjectIvar(id o, const char *name) {
    if (!o) return nil;
    Ivar v = PVFindIvar(object_getClass(o), name);
    if (!v) return nil;
    ptrdiff_t off = ivar_getOffset(v);
    if (off < 8 || (size_t)off + 8 > malloc_size((__bridge void *)o)) return nil;
    void *p = *(void **)((uint8_t *)(__bridge void *)o + off);
    return PVIsLiveObject(p) ? (__bridge id)p : nil;
}
/// A Swift String stored property: small strings live in the two words, long
/// native ones in a heap buffer (UTF-8 at +32), bridged ones are an NSString.
static NSString *PVStringIvar(id o, const char *name) {
    if (!o) return nil;
    Ivar v = PVFindIvar(object_getClass(o), name);
    if (!v) return nil;
    ptrdiff_t off = ivar_getOffset(v);
    if (off < 8 || (size_t)off + 16 > malloc_size((__bridge void *)o)) return nil;
    const uint64_t *w = (const uint64_t *)((uint8_t *)(__bridge void *)o + off);
    uint64_t count = w[0], obj = w[1];
    if ((obj >> 61) == 0x7) {                                  // small ASCII/UTF-8, up to 15 bytes
        NSUInteger len = (NSUInteger)((obj >> 56) & 0xF);
        uint8_t bytes[16];
        memcpy(bytes, &count, 8); memcpy(bytes + 8, &obj, 8);
        return len ? [[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding] : @"";
    }
    if (obj & (1ULL << 61)) return nil;
    uint64_t ptr = obj & 0x0FFFFFFFFFFFFFFFULL;
    if (!ptr) return nil;
    if (obj & (1ULL << 62))
        return PVIsLiveObject((void *)ptr) && [(__bridge id)(void *)ptr isKindOfClass:NSString.class] ? (__bridge NSString *)(void *)ptr : nil;
    uint64_t len = count & 0x0000FFFFFFFFFFFFULL;
    if (!len || len > 256 || ptr < 0x100000000ULL || malloc_size((void *)ptr) < len + 32) return nil;
    return [[NSString alloc] initWithBytes:(const void *)(ptr + 32) length:(NSUInteger)len encoding:NSUTF8StringEncoding];
}

/// The signed-in account, from Zalo's own effect loader (signature checked).
static NSString *PVMyUid(void) {
    Class c = NSClassFromString(@"IMEffectLoader");
    SEL s = NSSelectorFromString(@"loginUserID");
    Method m = c ? class_getClassMethod(c, s) : NULL;
    const char *t = m ? method_getTypeEncoding(m) : NULL;
    if (!t || strcmp(t, "@16@0:8") != 0) return nil;
    @try {
        id v = ((id (*)(id, SEL))objc_msgSend)(c, s);
        if ([v isKindOfClass:NSString.class]) return v;
        if ([v isKindOfClass:NSNumber.class]) return [v stringValue];
    } @catch (NSException *e) {}
    return nil;
}

static void PVOnce(UIViewController *vc, NSString *line) {
    NSMutableSet *said = objc_getAssociatedObject(vc, &kLoggedKey);
    if (!said) { said = [NSMutableSet set]; objc_setAssociatedObject(vc, &kLoggedKey, said, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    if ([said containsObject:line]) return;
    [said addObject:line];
    PVLog(@"%@", line);
}

static BOOL PVIsMine(UIViewController *vc) {
    NSNumber *cached = objc_getAssociatedObject(vc, &kMineKey);
    if (cached) return cached.boolValue;
    NSString *me = PVMyUid(), *shown = PVStringIvar(vc, "userId");
    if (!me.length || !shown.length) { PVOnce(vc, @"profile: no uid"); return NO; }   // not cached: may be ready later
    BOOL mine = [me isEqualToString:shown];
    objc_setAssociatedObject(vc, &kMineKey, @(mine), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!mine) PVOnce(vc, @"profile: not mine");
    return mine;
}

#pragma mark - Views

static UIImage *PVLargestImage(UIView *v, int depth) {
    if (!v || depth > 6) return nil;
    UIImage *best = nil; CGFloat area = 0;
    if ([v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image) {
        UIImage *i = ((UIImageView *)v).image;
        best = i; area = i.size.width * i.size.height;
    }
    for (UIView *s in v.subviews) {
        UIImage *i = PVLargestImage(s, depth + 1);
        if (i && i.size.width * i.size.height > area) { best = i; area = i.size.width * i.size.height; }
    }
    return best;
}

@interface PVProfileBackdrop : UIView
@property (nonatomic, strong) UIImageView *image;
@property (nonatomic, strong) CAGradientLayer *fade;
@end
@implementation PVProfileBackdrop
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.userInteractionEnabled = NO;
        self.clipsToBounds = YES;
        _image = [UIImageView new];
        _image.contentMode = UIViewContentModeScaleAspectFill;
        _image.clipsToBounds = YES;
        [self addSubview:_image];
        _fade = [CAGradientLayer layer];
        [self.layer addSublayer:_fade];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _image.frame = self.bounds;
    _fade.frame = self.bounds;
    UIColor *page = self.superview.backgroundColor ?: UIColor.systemBackgroundColor;
    page = [page resolvedColorWithTraitCollection:self.traitCollection];
    _fade.colors = @[ (id)[page colorWithAlphaComponent:0.15].CGColor, (id)[page colorWithAlphaComponent:0.0].CGColor,
                      (id)[page colorWithAlphaComponent:0.55].CGColor, (id)page.CGColor ];
    _fade.locations = @[ @0.0, @0.25, @0.62, @1.0 ];
}
@end

/// Keeps the backdrop moving with the page: it scrolls up with the content and
/// stretches when the page is pulled down.
@interface PVProfileScrollObserver : NSObject
@property (nonatomic, weak) UIScrollView *scroll;
@property (nonatomic, weak) PVProfileBackdrop *backdrop;
@end
@implementation PVProfileScrollObserver
- (void)observeValueForKeyPath:(NSString *)k ofObject:(id)o change:(NSDictionary *)c context:(void *)ctx { [self update]; }
- (void)update {
    UIScrollView *s = self.scroll; PVProfileBackdrop *b = self.backdrop;
    if (!s || !b) return;
    CGFloat pulled = s.contentOffset.y + s.adjustedContentInset.top;   // 0 at rest, < 0 when pulled down
    if (pulled < 0) {
        // Grow from the top edge: scale about the centre, then shift so the top stays put.
        CGFloat h = b.bounds.size.height, k = (h - pulled) / MAX(h, 1);
        b.transform = CGAffineTransformMake(k, 0, 0, k, 0, (k - 1) * h / 2);
    } else {
        b.transform = CGAffineTransformMakeTranslation(0, -pulled);
    }
}
- (void)dealloc { @try { [self.scroll removeObserver:self forKeyPath:@"contentOffset"]; } @catch (NSException *e) {} }
@end

static void PVClearBackgrounds(UIView *cell, UIView *keep) {
    cell.backgroundColor = UIColor.clearColor;
    if ([cell isKindOfClass:UICollectionViewCell.class]) {
        ((UICollectionViewCell *)cell).contentView.backgroundColor = UIColor.clearColor;
        ((UICollectionViewCell *)cell).backgroundView.backgroundColor = UIColor.clearColor;
    }
    const char *names[] = { "coverBottomHideView", "coverFakeView", "containerView" };
    for (int i = 0; i < 3; i++) {
        UIView *v = PVObjectIvar(cell, names[i]);
        if ([v isKindOfClass:UIView.class] && v != keep) v.backgroundColor = UIColor.clearColor;
    }
}

static void PVStyleHeader(UICollectionViewCell *cell) {
    UILabel *name = PVObjectIvar(cell, "nameLabel");
    if ([name isKindOfClass:UILabel.class]) {
        UIFont *big = [UIFont systemFontOfSize:30 weight:UIFontWeightHeavy];
        if (![name.font isEqual:big]) { name.font = big; name.adjustsFontSizeToFitWidth = YES; name.minimumScaleFactor = 0.6; }
    }
    UIView *avatar = PVObjectIvar(cell, "avatarView");
    if (![avatar isKindOfClass:UIView.class] || !avatar.superview || avatar.bounds.size.width < 20) return;
    CAGradientLayer *ring = objc_getAssociatedObject(avatar, &kRingKey);
    if (!ring) {
        ring = [CAGradientLayer layer];
        ring.colors = @[ (id)[UIColor colorWithRed:0.18 green:0.55 blue:1 alpha:1].CGColor,
                         (id)[UIColor colorWithRed:0.25 green:0.9 blue:0.75 alpha:1].CGColor ];
        ring.startPoint = CGPointMake(0, 0); ring.endPoint = CGPointMake(1, 1);
        CAShapeLayer *mask = [CAShapeLayer layer];
        mask.fillColor = UIColor.clearColor.CGColor; mask.strokeColor = UIColor.blackColor.CGColor; mask.lineWidth = 4;
        ring.mask = mask;
        objc_setAssociatedObject(avatar, &kRingKey, ring, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (ring.superlayer != avatar.superview.layer) [avatar.superview.layer insertSublayer:ring above:avatar.layer];
    CGRect r = CGRectInset(avatar.frame, -6, -6);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    ring.frame = r;
    ((CAShapeLayer *)ring.mask).path = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(CGRectMake(0, 0, r.size.width, r.size.height), 2, 2)].CGPath;
    [CATransaction commit];
}

void PVProfileStyleApply(UIViewController *vc) {
    if (![NSUserDefaults.standardUserDefaults boolForKey:PVProfileStyleKey] || !vc.viewIfLoaded.window) return;
    @try {
        if (!PVIsMine(vc)) return;
        UIView *root = vc.view;
        UICollectionView *list = PVObjectIvar(vc, "collectionView");
        if (![list isKindOfClass:UICollectionView.class]) { PVOnce(vc, @"profile: no header"); return; }
        UIView *cover = PVObjectIvar(vc, "coverView");
        if (![cover isKindOfClass:UIView.class]) cover = nil;

        UICollectionViewCell *header = nil;
        for (UICollectionViewCell *c in list.visibleCells) {
            NSString *n = NSStringFromClass(c.class);
            if ([n hasPrefix:@"_TtC9ProfileUI"] && [n containsString:@"HeaderView"]) { header = c; break; }
        }

        PVProfileBackdrop *back = objc_getAssociatedObject(vc, &kBackdropKey);
        UIImage *photo = PVLargestImage(cover ?: header, 0);
        if (!back) {
            if (!photo) return;                        // the cover has not loaded yet
            back = [PVProfileBackdrop new];
            objc_setAssociatedObject(vc, &kBackdropKey, back, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            PVProfileScrollObserver *obs = [PVProfileScrollObserver new];
            obs.scroll = list; obs.backdrop = back;
            [list addObserver:obs forKeyPath:@"contentOffset" options:0 context:NULL];
            objc_setAssociatedObject(vc, &kObserverKey, obs, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            PVOnce(vc, @"profile: styled");
        }
        if (photo && back.image.image != photo) back.image.image = photo;
        // Right under the list, so nothing of Zalo's covers it but the page stays on top.
        UIView *host = list.superview ?: root;
        NSUInteger li = [host.subviews indexOfObjectIdenticalTo:list], bi = [host.subviews indexOfObjectIdenticalTo:back];
        if (back.superview != host || bi == NSNotFound || bi + 1 != li) [host insertSubview:back belowSubview:list];
        CGFloat w = host.bounds.size.width;
        CGRect frame = CGRectMake(0, list.frame.origin.y, w, MIN(w * 1.3, root.bounds.size.height * 0.62));
        if (!CGRectEqualToRect(back.bounds, (CGRect){ CGPointZero, frame.size }) || back.center.y != CGRectGetMidY(frame)) {
            back.transform = CGAffineTransformIdentity;
            back.frame = frame;
        }
        [(PVProfileScrollObserver *)objc_getAssociatedObject(vc, &kObserverKey) update];

        // Zalo's own cover and the list stay where they are, see-through.
        if (cover && cover.alpha > 0) cover.alpha = 0;
        if (![list.backgroundColor isEqual:UIColor.clearColor]) list.backgroundColor = UIColor.clearColor;
        if (header) { PVClearBackgrounds(header, nil); PVStyleHeader(header); }
    } @catch (NSException *e) {
        PVOnce(vc, @"profile: no header");
    }
}
