// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVGlass.h"
#import "PVLog.h"
#import <objc/runtime.h>
#import <objc/message.h>

NSString *const PVGlassBubbleKey = @"pvx.glass.bubble";
NSString *const PVGlassHeaderKey = @"pvx.glass.header";

BOOL PVGlassBubblesOn(void) { return [NSUserDefaults.standardUserDefaults boolForKey:PVGlassBubbleKey]; }
BOOL PVGlassHeaderOn(void) { return [NSUserDefaults.standardUserDefaults boolForKey:PVGlassHeaderKey]; }

static const NSInteger kPillTag = 0x5A4750;   // "ZGP"
static char kBubbleGlassKey, kBubbleSavedKey, kBubbleOutKey, kPillsKey, kPillModeKey;

static BOOL PVDark(UIView *v) { return v.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark; }

static void PVGlassSay(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        PVLog(@"ui: glass bubbles=%@ header=%@ native=%@", PVGlassBubblesOn() ? @"on" : @"off",
              PVGlassHeaderOn() ? @"on" : @"off", NSClassFromString(@"UIGlassEffect") ? @"yes" : @"no");
    });
}

/// UIGlassEffect on iOS 26 (style 0 regular, 1 clear); a thin material before that.
static UIVisualEffect *PVGlassEffect(NSInteger style, UIColor *tint) {
    Class c = NSClassFromString(@"UIGlassEffect");
    if (!c) return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial];
    id e = [c respondsToSelector:@selector(effectWithStyle:)]
        ? ((id (*)(id, SEL, NSInteger))objc_msgSend)(c, @selector(effectWithStyle:), style)
        : [c new];
    if (tint && [e respondsToSelector:@selector(setTintColor:)]) ((void (*)(id, SEL, id))objc_msgSend)(e, @selector(setTintColor:), tint);
    if ([e respondsToSelector:@selector(setInteractive:)]) ((void (*)(id, SEL, BOOL))objc_msgSend)(e, @selector(setInteractive:), NO);
    return e;
}

#pragma mark - Bubbles

static Class PVMsgCellClass(void) {
    static Class c; static dispatch_once_t once;
    dispatch_once(&once, ^{ c = NSClassFromString(@"ALMessageTableItemCell"); });
    return c;
}

static BOOL PVInMessageCell(UIView *v) {
    Class c = PVMsgCellClass();
    if (!c) return NO;
    UIView *p = v.superview;
    for (int i = 0; p && i < 5; i++, p = p.superview)
        if ([p isKindOfClass:c]) return YES;
    return NO;
}

UIImage *PVGlassBubbleImage(UIButton *bubble, UIImage *image, UIControlState state) {
    if (!PVGlassBubblesOn() || !PVInMessageCell(bubble)) return image;
    NSMutableDictionary *saved = objc_getAssociatedObject(bubble, &kBubbleSavedKey);
    if (!saved) {
        saved = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(bubble, &kBubbleSavedKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (image) saved[@(state)] = image; else [saved removeObjectForKey:@(state)];
    return nil;
}

/// MenuButton overrides insertSubview:…, so the glass goes in through UIView's own method.
static void PVInsertAtBack(UIView *host, UIView *v) {
    void (*ins)(id, SEL, UIView *, NSInteger) = (void (*)(id, SEL, UIView *, NSInteger))
        class_getMethodImplementation(UIView.class, @selector(insertSubview:atIndex:));
    ins(host, @selector(insertSubview:atIndex:), v, 0);
}

static UIColor *PVOutgoingTint(BOOL dark) {
    NSString *hex = [NSUserDefaults.standardUserDefaults stringForKey:@"pvx.accent"];
    unsigned v = 0;
    UIColor *c = [UIColor colorWithRed:0.0 green:0.41 blue:1.0 alpha:1];
    if (hex.length == 6 && [[NSScanner scannerWithString:hex] scanHexInt:&v])
        c = [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0 green:((v >> 8) & 0xFF) / 255.0 blue:(v & 0xFF) / 255.0 alpha:1];
    return [c colorWithAlphaComponent:dark ? 0.55 : 0.24];
}

/// Light: frosted glass, outgoing a little blue. Dark: clear glass so the bubble
/// isn't a flat grey slab; outgoing a deeper blue, incoming a faint light edge.
static UIVisualEffect *PVBubbleEffect(BOOL out, BOOL dark) {
    if (dark) return PVGlassEffect(1, out ? PVOutgoingTint(YES) : [UIColor colorWithWhite:1 alpha:0.10]);
    return PVGlassEffect(0, out ? PVOutgoingTint(NO) : nil);
}

void PVGlassBubbleCell(UIView *cell) {
    if (![cell respondsToSelector:@selector(menuButton)]) return;
    UIButton *b = ((id (*)(id, SEL))objc_msgSend)(cell, @selector(menuButton));
    if (![b isKindOfClass:UIButton.class]) return;
    UIVisualEffectView *g = objc_getAssociatedObject(b, &kBubbleGlassKey);
    BOOL want = PVGlassBubblesOn() && PVMsgCellClass() && [cell isKindOfClass:PVMsgCellClass()];
    if (!want) {
        if (g) { [g removeFromSuperview]; objc_setAssociatedObject(b, &kBubbleGlassKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
        NSDictionary *saved = [objc_getAssociatedObject(b, &kBubbleSavedKey) copy];
        if (saved.count) {
            objc_setAssociatedObject(b, &kBubbleSavedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            for (NSNumber *st in saved) [b setBackgroundImage:saved[st] forState:st.unsignedIntegerValue];
        }
        return;
    }
    PVGlassSay();
    // An image set before the cell held the bubble: take it off now (the hook keeps it).
    UIImage *cur = [b backgroundImageForState:UIControlStateNormal];
    if (cur) [b setBackgroundImage:cur forState:UIControlStateNormal];

    CGSize s = b.bounds.size;
    if (s.width < 8 || s.height < 8) return;
    BOOL out = CGRectGetMidX([b convertRect:b.bounds toView:cell]) > cell.bounds.size.width * 0.5;
    BOOL dark = PVDark(cell);
    NSInteger mode = (out ? 1 : 0) | (dark ? 2 : 0);
    NSNumber *was = objc_getAssociatedObject(b, &kBubbleOutKey);
    if (!g) {
        g = [[UIVisualEffectView alloc] initWithEffect:PVBubbleEffect(out, dark)];
        g.tag = kPillTag + 1;
        g.userInteractionEnabled = NO;
        g.clipsToBounds = YES;
        g.layer.cornerCurve = kCACornerCurveContinuous;
        g.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(b, &kBubbleGlassKey, g, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (was && was.integerValue != mode) {
        g.effect = PVBubbleEffect(out, dark);
    }
    g.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    objc_setAssociatedObject(b, &kBubbleOutKey, @(mode), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (g.superview != b) PVInsertAtBack(b, g);
    else if (b.subviews.firstObject != g) [b sendSubviewToBack:g];
    g.frame = b.bounds;
    g.layer.cornerRadius = MIN(18.0, s.height / 2);
}

#pragma mark - Header buttons

static BOOL PVHasGlassInside(UIView *v, int depth) {
    if (depth > 2) return NO;
    for (UIView *s in v.subviews) {
        if ([s isKindOfClass:UIVisualEffectView.class] && s.bounds.size.width >= v.bounds.size.width * 0.7) return YES;
        if (PVHasGlassInside(s, depth + 1)) return YES;
    }
    return NO;
}

static BOOL PVGlassyName(UIView *v) {
    NSString *n = NSStringFromClass(v.class);
    return [v isKindOfClass:UIVisualEffectView.class] || [n containsString:@"Glass"] || [n containsString:@"Platter"];
}

static void PVCollect(UIView *v, UIWindow *w, CGFloat top, BOOL inGlass, NSMutableArray<UIControl *> *out, int depth) {
    if (depth > 10 || v.hidden || v.alpha < 0.05 || v.tag == kPillTag) return;
    CGRect r = [v convertRect:v.bounds toView:w];
    if (CGRectGetMinY(r) > top + 64 || CGRectGetMaxY(r) < top - 8) return;
    if (depth > 0 && [v isKindOfClass:UIScrollView.class]) return;
    inGlass = inGlass || PVGlassyName(v);
    if ([v isKindOfClass:UIControl.class]) {
        if (inGlass || [v isKindOfClass:UITextField.class] || [v isKindOfClass:UISwitch.class] ||
            [v isKindOfClass:UISlider.class] || [v isKindOfClass:UISegmentedControl.class]) return;
        CGFloat cw = r.size.width, ch = r.size.height;
        if (cw < 20 || ch < 20 || cw > 64 || ch > 56) return;
        if (CGRectGetMinY(r) < top - 8 || CGRectGetMaxY(r) > top + 64) return;
        if (CGRectGetMaxX(r) <= 0 || CGRectGetMinX(r) >= w.bounds.size.width) return;
        if (PVHasGlassInside(v, 0)) return;
        [out addObject:(UIControl *)v];
        return;
    }
    for (UIView *s in v.subviews) PVCollect(s, w, top, inGlass, out, depth + 1);
}

static BOOL PVIsContainer(UIViewController *vc) {
    return [vc isKindOfClass:UINavigationController.class] || [vc isKindOfClass:UITabBarController.class] ||
           [vc isKindOfClass:UIPageViewController.class] || [vc isKindOfClass:UIAlertController.class] ||
           [vc isKindOfClass:UISplitViewController.class];
}

static void PVDropPills(UIViewController *vc) {
    NSMutableArray *pills = objc_getAssociatedObject(vc, &kPillsKey);
    for (UIView *p in pills) [p removeFromSuperview];
    [pills removeAllObjects];
}

void PVGlassHeader(UIViewController *vc) {
    if (!PVGlassHeaderOn()) {
        if (objc_getAssociatedObject(vc, &kPillsKey)) PVDropPills(vc);
        return;
    }
    if (!vc.isViewLoaded || PVIsContainer(vc)) return;
    UIWindow *w = vc.view.window;
    if (!w || vc.view.bounds.size.width < w.bounds.size.width * 0.9 || vc.view.bounds.size.height < 300) return;
    PVGlassSay();
    CGFloat top = MAX(20.0, w.safeAreaInsets.top);

    NSMutableArray<UIControl *> *found = [NSMutableArray array];
    PVCollect(vc.view, w, top, NO, found, 0);
    UINavigationBar *bar = vc.navigationController.navigationBar;
    if (bar && !bar.hidden && vc.navigationController.topViewController == vc) PVCollect(bar, w, top, NO, found, 0);

    // Neighbours in one superview share a pill, like iOS 26 groups bar buttons.
    [found sortUsingComparator:^NSComparisonResult(UIControl *a, UIControl *b) {
        if (a.superview != b.superview) return (uintptr_t)a.superview < (uintptr_t)b.superview ? NSOrderedAscending : NSOrderedDescending;
        return a.frame.origin.x < b.frame.origin.x ? NSOrderedAscending : NSOrderedDescending;
    }];
    NSMutableArray<NSMutableArray<UIControl *> *> *groups = [NSMutableArray array];
    for (UIControl *c in found) {
        NSMutableArray *g = groups.lastObject;
        UIControl *last = g.lastObject;
        if (last && last.superview == c.superview && CGRectGetMinX(c.frame) - CGRectGetMaxX(last.frame) <= 10 &&
            fabs(CGRectGetMidY(c.frame) - CGRectGetMidY(last.frame)) <= 6) [g addObject:c];
        else [groups addObject:[NSMutableArray arrayWithObject:c]];
    }

    NSMutableArray<UIVisualEffectView *> *pills = objc_getAssociatedObject(vc, &kPillsKey);
    if (!pills) { pills = [NSMutableArray array]; objc_setAssociatedObject(vc, &kPillsKey, pills, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    NSUInteger used = 0;
    for (NSArray<UIControl *> *g in groups) {
        UIView *sup = g.firstObject.superview;
        CGRect u = g.firstObject.frame;
        for (UIControl *c in g) u = CGRectUnion(u, c.frame);
        // Another screen (parent or child) already put a pill here.
        BOOL taken = NO;
        for (UIView *s in sup.subviews)
            if (s.tag == kPillTag && ![pills containsObject:(UIVisualEffectView *)s] && CGRectContainsPoint(s.frame, CGPointMake(CGRectGetMidX(u), CGRectGetMidY(u)))) { taken = YES; break; }
        if (taken) continue;
        CGFloat h = MAX(36.0, u.size.height + 4);
        CGFloat wd = g.count == 1 ? MAX(h, u.size.width + 4) : u.size.width + 16;
        CGRect f = CGRectMake(CGRectGetMidX(u) - wd / 2, CGRectGetMidY(u) - h / 2, wd, h);

        BOOL dark = PVDark(sup);
        UIVisualEffectView *p = used < pills.count ? pills[used] : nil;
        if (p && [objc_getAssociatedObject(p, &kPillModeKey) boolValue] != dark) {
            p.effect = PVGlassEffect(1, [UIColor colorWithWhite:dark ? 1 : 0 alpha:dark ? 0.08 : 0.10]);
        }
        if (!p) {
            p = [[UIVisualEffectView alloc] initWithEffect:PVGlassEffect(1, [UIColor colorWithWhite:dark ? 1 : 0 alpha:dark ? 0.08 : 0.10])];
            p.tag = kPillTag;
            p.userInteractionEnabled = NO;
            p.clipsToBounds = YES;
            p.layer.cornerCurve = kCACornerCurveContinuous;
            [pills addObject:p];
        }
        objc_setAssociatedObject(p, &kPillModeKey, @(dark), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        p.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        used++;
        UIView *first = g.firstObject;
        for (UIControl *c in g) if ([sup.subviews indexOfObject:c] < [sup.subviews indexOfObject:first]) first = c;
        if (p.superview != sup || [sup.subviews indexOfObject:p] > [sup.subviews indexOfObject:first])
            [sup insertSubview:p belowSubview:first];
        if (!CGRectEqualToRect(p.frame, f)) p.frame = f;
        p.layer.cornerRadius = h / 2;
    }
    while (pills.count > used) { [pills.lastObject removeFromSuperview]; [pills removeLastObject]; }
}
