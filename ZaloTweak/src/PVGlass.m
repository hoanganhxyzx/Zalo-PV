// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVGlass.h"
#import "PVExtras.h"
#import "PVLog.h"
#import <objc/runtime.h>
#import <objc/message.h>

NSString *const PVGlassBubbleKey = @"pvx.glass.bubble";
NSString *const PVGlassHeaderKey = @"pvx.glass.header";
NSString *const PVGlassIconTabsKey = @"pvx.glass.icontabs";

BOOL PVGlassBubblesOn(void) { return [NSUserDefaults.standardUserDefaults boolForKey:PVGlassBubbleKey]; }
BOOL PVGlassHeaderOn(void) { return [NSUserDefaults.standardUserDefaults boolForKey:PVGlassHeaderKey]; }

static const NSInteger kPillTag = 0x5A4750;   // "ZGP"
static char kBubbleBackKey, kBubbleSavedKey, kPillsKey, kCtrlPillKey, kOrigZKey, kPillCtrlsKey, kHeaderTimeKey, kHeaderSizeKey;

static void PVRestoreControls(UIView *p) {
    NSHashTable *ctrls = objc_getAssociatedObject(p, &kPillCtrlsKey);
    for (UIControl *c in ctrls.allObjects) {
        NSNumber *origZ = objc_getAssociatedObject(c, &kOrigZKey);
        if (origZ) {
            c.layer.zPosition = (CGFloat)origZ.doubleValue;
            objc_setAssociatedObject(c, &kOrigZKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    [ctrls removeAllObjects];
}

static void PVGlassSay(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        PVLog(@"ui: glass bubbles=%@ header=%@ native=%@", PVGlassBubblesOn() ? @"on" : @"off",
              PVGlassHeaderOn() ? @"on" : @"off", NSClassFromString(@"UIGlassEffect") ? @"yes" : @"no");
    });
}

void PVGlassStartSystem(void) {
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 26) return;
    if ([NSBundle.mainBundle.bundlePath.pathExtension.lowercaseString isEqualToString:@"appex"]) return;
    // The Info.plist key alone leaves parts of iOS 26's design off for this app; these
    // let UIKit use it in full (floating tab bar, glass that shows its true colours).
    CFPreferencesSetAppValue(CFSTR("com.apple.SwiftUI.IgnoreSolariumLinkedOnCheck"), kCFBooleanTrue, kCFPreferencesCurrentApplication);
    CFPreferencesSetAppValue(CFSTR("com.apple.SwiftUI.IgnoreSolariumOptOut"), kCFBooleanTrue, kCFPreferencesCurrentApplication);
    CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication);
}

/// iOS 26 glass, not reacting to touch; nil before iOS 26. Style 0 is the frosted
/// one, 1 the clear one.
static UIVisualEffect *PVGlassOfStyle(NSInteger style, UIColor *tint) {
    Class c = NSClassFromString(@"UIGlassEffect");
    if (!c || ![c respondsToSelector:@selector(effectWithStyle:)]) return nil;
    id e = ((id (*)(id, SEL, NSInteger))objc_msgSend)(c, @selector(effectWithStyle:), style);
    if ([e respondsToSelector:@selector(setInteractive:)]) ((void (*)(id, SEL, BOOL))objc_msgSend)(e, @selector(setInteractive:), NO);
    if (tint && [e respondsToSelector:@selector(setTintColor:)]) ((void (*)(id, SEL, id))objc_msgSend)(e, @selector(setTintColor:), tint);
    return e;
}

static UIVisualEffect *PVClearGlass(UIColor *tint) { return PVGlassOfStyle(1, tint); }

static UIColor *PVAccent(void) {
    NSString *hex = [NSUserDefaults.standardUserDefaults stringForKey:@"pvx.accent"];
    unsigned v = 0;
    if (hex.length == 6 && [[NSScanner scannerWithString:hex] scanHexInt:&v])
        return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0 green:((v >> 8) & 0xFF) / 255.0 blue:(v & 0xFF) / 255.0 alpha:1];
    return [UIColor colorWithRed:0.0 green:0.41 blue:1.0 alpha:1];
}

#pragma mark - The glass look

/// A drawn glass surface: see-through fill, a light rim and a soft highlight on
/// top. Real UIGlassEffect has nothing to bend over Zalo's flat black or grey and
/// turns invisible or black, and it replays its appear animation every time a
/// chat cell is reused — so lists and headers use this, which always shows.
typedef NS_ENUM(NSInteger, PVGlassKind) { PVGlassIncoming, PVGlassOutgoing, PVGlassPill };

@interface PVGlassLook : UIView
@property (nonatomic) PVGlassKind kind;
- (instancetype)initWithKind:(PVGlassKind)kind;
- (void)setRadius:(CGFloat)r;
@end

@implementation PVGlassLook {
    CAGradientLayer *_shine;
    UIVisualEffectView *_glass;   // iOS 26: real glass; the drawn look is only the fallback
    UIView *_tint;                // outgoing colour over the glass, so reused cells never swap effects
    NSInteger _effectShade;       // which shade the glass effect was made with, 0 = none
    NSInteger _styled;   // kind*2+dark+1 last drawn, 0 = never
}
- (instancetype)initWithKind:(PVGlassKind)kind {
    if ((self = [super initWithFrame:CGRectZero])) {
        _kind = kind;
        self.userInteractionEnabled = NO;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.masksToBounds = YES;
        _shine = [CAGradientLayer layer];
        _shine.startPoint = CGPointMake(0.5, 0);
        _shine.endPoint = CGPointMake(0.5, 1);
        _shine.locations = @[ @0, @0.55 ];
        [self.layer addSublayer:_shine];
        if (PVClearGlass(nil)) {
            _shine.hidden = YES;
            _glass = [[UIVisualEffectView alloc] initWithEffect:nil];
            _glass.userInteractionEnabled = NO;
            _glass.clipsToBounds = YES;
            _glass.layer.cornerCurve = kCACornerCurveContinuous;
            _glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [self addSubview:_glass];
            _tint = [UIView new];
            _tint.userInteractionEnabled = NO;
            _tint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [_glass.contentView addSubview:_tint];
        }
    }
    return self;
}

- (void)setRadius:(CGFloat)r { self.layer.cornerRadius = r; _glass.layer.cornerRadius = r; }

- (void)styleGlass:(BOOL)dark {
    BOOL pill = _kind == PVGlassPill;
    // Headers keep dark polarity so Zalo's white icons stay crisp; bubbles follow the app.
    UIUserInterfaceStyle look = pill || dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    UIColor *tint = pill ? [UIColor colorWithWhite:0 alpha:dark ? 0.08 : 0.14] : nil;
    [UIView performWithoutAnimation:^{
        self->_glass.overrideUserInterfaceStyle = look;
        // Setting a glass effect again replays its appear animation: the pills
        // blinked on every restyle. Set it only when it is missing or its shade changes.
        NSInteger shadeKey = pill ? (dark ? 2 : 1) : 3;
        if (!self->_glass.effect || self->_effectShade != shadeKey) {
            self->_effectShade = shadeKey;
            self->_glass.effect = PVClearGlass(tint);   // bubbles and pills bend the picture
        }
        // Clear glass lets a bright picture through; a light shade keeps names readable.
        BOOL shade = self->_kind == PVGlassIncoming && dark;
        self->_tint.hidden = self->_kind != PVGlassOutgoing && !shade;
        self->_tint.backgroundColor = shade ? [UIColor colorWithWhite:0 alpha:0.18]
            : [PVAccent() colorWithAlphaComponent:dark ? 0.30 : 0.16];
    }];
    self.backgroundColor = UIColor.clearColor;
    self.layer.borderWidth = 0;
}
- (void)setKind:(PVGlassKind)kind { if (_kind != kind) { _kind = kind; _styled = 0; [self setNeedsLayout]; } }
- (void)traitCollectionDidChange:(UITraitCollection *)prev { [super traitCollectionDidChange:prev]; _styled = 0; [self setNeedsLayout]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    NSInteger want = _kind * 2 + (dark ? 1 : 0) + 1;
    if (_styled != want && _glass) {
        _styled = want;
        [self styleGlass:dark];
    } else if (_styled != want) {
        _styled = want;
        UIColor *fill, *rim; CGFloat shine;
        switch (_kind) {
            case PVGlassOutgoing:
                fill = [PVAccent() colorWithAlphaComponent:dark ? 0.42 : 0.20];
                rim = [UIColor colorWithWhite:1 alpha:dark ? 0.22 : 0.55];
                shine = dark ? 0.16 : 0.35;
                break;
            case PVGlassIncoming:
                fill = dark ? [UIColor colorWithWhite:1 alpha:0.13] : [UIColor colorWithWhite:1 alpha:0.62];
                rim = dark ? [UIColor colorWithWhite:1 alpha:0.18] : [UIColor colorWithWhite:0 alpha:0.06];
                shine = dark ? 0.12 : 0.45;
                break;
            default:
                fill = dark ? [UIColor colorWithWhite:1 alpha:0.10] : [UIColor colorWithWhite:1 alpha:0.24];
                rim = [UIColor colorWithWhite:1 alpha:dark ? 0.16 : 0.45];
                shine = dark ? 0.10 : 0.30;
                break;
        }
        self.backgroundColor = fill;
        self.layer.borderColor = rim.CGColor;
        self.layer.borderWidth = 1.0;
        _shine.colors = @[ (id)[UIColor colorWithWhite:1 alpha:shine].CGColor, (id)[UIColor colorWithWhite:1 alpha:0].CGColor ];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _shine.frame = self.bounds;
    [CATransaction commit];
    if (_glass) {
        _glass.frame = self.bounds;
        _tint.frame = _glass.contentView.bounds;
        _glass.layer.cornerRadius = self.layer.cornerRadius;
    }
}
@end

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
    // Only once the drawn glass sits in this bubble: never leave it bare.
    if (!PVGlassBubblesOn() || !PVInMessageCell(bubble) || !objc_getAssociatedObject(bubble, &kBubbleBackKey)) return image;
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

void PVGlassBubbleCell(UIView *cell) {
    if (![cell respondsToSelector:@selector(menuButton)]) return;
    UIButton *b = ((id (*)(id, SEL))objc_msgSend)(cell, @selector(menuButton));
    if (![b isKindOfClass:UIButton.class]) return;
    PVGlassLook *g = objc_getAssociatedObject(b, &kBubbleBackKey);
    BOOL want = PVGlassBubblesOn() && PVMsgCellClass() && [cell isKindOfClass:PVMsgCellClass()];
    if (!want) {
        if (g) { [g removeFromSuperview]; objc_setAssociatedObject(b, &kBubbleBackKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
        NSDictionary *saved = [objc_getAssociatedObject(b, &kBubbleSavedKey) copy];
        if (saved.count) {
            objc_setAssociatedObject(b, &kBubbleSavedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            for (NSNumber *st in saved) [b setBackgroundImage:saved[st] forState:st.unsignedIntegerValue];
        }
        return;
    }
    PVGlassSay();
    CGSize s = b.bounds.size;
    // Too small to be a bubble yet: leave Zalo's own drawing alone this pass.
    if (s.width < 8 || s.height < 8) return;
    BOOL out = CGRectGetMidX([b convertRect:b.bounds toView:cell]) > cell.bounds.size.width * 0.5;
    if (!g) {
        g = [[PVGlassLook alloc] initWithKind:out ? PVGlassOutgoing : PVGlassIncoming];
        g.tag = kPillTag + 1;
        g.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(b, &kBubbleBackKey, g, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    g.kind = out ? PVGlassOutgoing : PVGlassIncoming;
    [UIView performWithoutAnimation:^{
        if (g.superview != b) PVInsertAtBack(b, g);
        else if (b.subviews.firstObject != g) [b sendSubviewToBack:g];
        g.frame = b.bounds;
        [g setRadius:MIN(18.0, s.height / 2)];
    }];
    // Only now, with the glass in place, take Zalo's bubble image off (the hook keeps it).
    UIImage *cur = [b backgroundImageForState:UIControlStateNormal];
    if (cur) [b setBackgroundImage:cur forState:UIControlStateNormal];
}

void PVGlassBubble(UIButton *bubble) {
    Class c = PVMsgCellClass();
    if (!c || !PVGlassBubblesOn()) return;
    UIView *cell = bubble.superview;
    for (int i = 0; cell && i < 5; i++, cell = cell.superview) {
        if (![cell isKindOfClass:c]) continue;
        if ([cell respondsToSelector:@selector(menuButton)] &&
            ((id (*)(id, SEL))objc_msgSend)(cell, @selector(menuButton)) == bubble) PVGlassBubbleCell(cell);
        return;
    }
}

#pragma mark - Chat title bar

static BOOL PVIsChat(UIViewController *vc) {
    static Class base; static dispatch_once_t once;
    dispatch_once(&once, ^{ base = NSClassFromString(@"BaseChatTVC"); });
    return base && [vc isKindOfClass:base];
}

// The list's own capsules, wherever in the bar it put them.
static void PVHideListPanes(UIView *v, int depth) {
    for (UIView *sub in v.subviews) {
        if ([NSStringFromClass(sub.class) isEqualToString:@"PVPane"]) sub.hidden = YES;
        else if (depth > 0) PVHideListPanes(sub, depth - 1);
    }
}

// The content can be INSIDE UXNavigationBar, or next to it. During
// transitions pick the front visible instance, not the departing title.
static UIView *PVBarContent(UINavigationBar *bar) {
    for (UIView *parent in @[bar,bar.superview ?: bar]) {
        for (UIView *v in parent.subviews.reverseObjectEnumerator) {
            if (v.hidden || v.alpha <= .01 || v.bounds.size.width < bar.bounds.size.width*.6 ||
                ![NSStringFromClass(v.class) containsString:@"ZDSNavigationBarContentView"]) continue;
            if (CGRectIntersectsRect(v.frame, [bar convertRect:bar.bounds toView:parent])) return v;
        }
    }
    return nil;
}
static void PVOrderChatPane(UIView *pane, UIView *content) {
    UIView *parent = content.superview;
    if (!parent || !pane) return;
    NSArray *views = parent.subviews;
    NSUInteger index = [views indexOfObjectIdenticalTo:content];
    if (index == NSNotFound) return;
    // The video background can be inserted *between* the pane and the controls.
    if (!index || views[index-1] != pane) [parent insertSubview:pane belowSubview:content];
}
// Zalo's own header background (_ZDSNavigationBarBackgroundView) next to the bar.
// The video slice sits in it, so a capsule anywhere below it is hidden (3.34 log:
// "chatbar=UXNavigationBar own=0", the capsule was behind the header background).
static UIView *PVBarBackground(UINavigationBar *bar) {
    CGRect barRect = bar.frame;
    for (UIView *parent in @[bar, bar.superview ?: bar]) {
        for (UIView *v in parent.subviews.reverseObjectEnumerator) {
            if (v.hidden || v.alpha <= .01 || ![NSStringFromClass(v.class) containsString:@"NavigationBarBackgroundView"]) continue;
            if (v.bounds.size.width < bar.bounds.size.width*.9) continue;
            CGRect r = parent == bar ? [bar convertRect:v.frame toView:bar.superview] : v.frame;
            if (CGRectIntersectsRect(r, barRect)) return v;
        }
    }
    return nil;
}
static char kChatBarKey;
void PVGlassReorderHeader(UIView *background) {
    // The capsule lives inside the header background: keep it above the video slice.
    for (UIView *v in background.subviews.reverseObjectEnumerator) {
        if (![v.accessibilityIdentifier isEqualToString:@"PVChatHeaderGlass"]) continue;
        if (!v.hidden && background.subviews.lastObject != v) [background bringSubviewToFront:v];
        return;
    }
    UIView *host = background.superview;
    UINavigationBar *bar = [host isKindOfClass:UINavigationBar.class] ? (id)host : nil;
    if (!bar) for (UIView *v in host.subviews)
        if ([v isKindOfClass:UINavigationBar.class]) { bar = (id)v; break; }
    if (!bar) return;
    UIView *pane = objc_getAssociatedObject(bar,&kChatBarKey);
    if (!pane || pane.hidden) return;
    UIView *content = PVBarContent(bar);
    if (content && content.superview == pane.superview) PVOrderChatPane(pane,content);
}
// The navigation bar stays from screen to screen. The chat used to show whatever
// capsule the message list had left on it, which the list takes away again
// whenever it reloads while the chat is open.
void PVGlassChatBar(UIViewController *vc) {
    UINavigationController *nav = vc.navigationController;
    if (!nav || vc.parentViewController != nav) return;
    UINavigationBar *bar = nav.navigationBar;
    PVGlassLook *pane = objc_getAssociatedObject(bar, &kChatBarKey);
    BOOL want = PVGlassHeaderOn() && PVClearGlass(nil) && PVIsChat(nav.topViewController) && !bar.hidden &&
                bar.bounds.size.height >= 36 && !UIAccessibilityIsReduceTransparencyEnabled();
    if (!want) { pane.hidden = YES; return; }
    // Below the words and buttons: under Zalo's own bar when it has one.
    UIView *content = PVBarContent(bar);
    UIView *back = content ? nil : PVBarBackground(bar);
    UIView *host = content ? content.superview : (back ?: bar);
    if (!pane) {
        pane = [[PVGlassLook alloc] initWithKind:PVGlassPill];
        pane.tag = kPillTag;
        pane.accessibilityIdentifier = @"PVChatHeaderGlass";
        objc_setAssociatedObject(bar, &kChatBarKey, pane, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGRect frame = CGRectMake(4, 2, bar.bounds.size.width - 8, MIN(44.0, bar.bounds.size.height - 4));
    [UIView performWithoutAnimation:^{
        if (content) {
            PVOrderChatPane(pane,content);
            CGRect rect = [bar convertRect:frame toView:host];
            rect.origin.y = round(CGRectGetMidY(content.frame) - rect.size.height/2);
            if (!CGRectEqualToRect(pane.frame,rect)) pane.frame = rect;
        } else if (back) {
            // One strip from the back button to the menu, on top of the video slice.
            if (pane.superview != back) [back addSubview:pane];
            else if (back.subviews.lastObject != pane) [back bringSubviewToFront:pane];
            CGRect rect = [bar convertRect:frame toView:back];
            if (!CGRectEqualToRect(pane.frame,rect)) pane.frame = rect;
        } else {
            if (pane.superview != bar) PVInsertAtBack(bar, pane);
            pane.frame = frame;
        }
        [pane setRadius:frame.size.height / 2];
        // Never two capsules on top of each other.
        PVHideListPanes(bar, 3);
        if (content) PVHideListPanes(content, 3);
    }];
    pane.hidden = NO;
    static BOOL said;
    if (!said) { said = YES; PVLog(@"ui: cover chatbar=%@ own=%d back=%d", NSStringFromClass(host.class), content != nil, back != nil); }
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

// The magnifier at the start of a search prompt ("Tìm kiếm", "Tra hóa đơn"): its
// words sit right next to it. It already lies on the search glass; a pill of its
// own peeked out above the field in the top-left corner and shook with the video.
static BOOL PVSearchPromptIcon(UIView *c) {
    UIView *row = c.superview;
    for (int level = 0; row && level < 2; level++, row = row.superview) {
        CGRect me = [c convertRect:c.bounds toView:row];
        for (UIView *s in row.subviews) {
            if (s == c || s.hidden || s.alpha < .05) continue;
            BOOL words = ([s isKindOfClass:UILabel.class] && ((UILabel *)s).text.length) ||
                         [s isKindOfClass:UITextField.class];
            if (!words) continue;
            CGRect r = s.frame;
            CGFloat gap = CGRectGetMinX(r) - CGRectGetMaxX(me);
            CGFloat overlap = MIN(CGRectGetMaxY(r), CGRectGetMaxY(me)) - MAX(CGRectGetMinY(r), CGRectGetMinY(me));
            if (gap >= -6 && gap <= 30 && overlap >= MIN(r.size.height, me.size.height) * .5) return YES;
        }
    }
    return NO;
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
        if (cw < 20 || ch < 20 || cw > 66 || ch > 56) return;
        if (CGRectGetMinY(r) < top - 18 || CGRectGetMaxY(r) > top + 64) return;
        if (CGRectGetMaxX(r) <= 0 || CGRectGetMinX(r) >= w.bounds.size.width) return;
        // Skip circular full-bleed profile photos/avatars, keep circular toolbar icon buttons.
        if (v.layer.cornerRadius >= MIN(cw,ch)*.42 && v.clipsToBounds && [v isKindOfClass:UIButton.class]) {
            UIImage *icon = ((UIButton *)v).currentImage;
            if (icon && !icon.isSymbolImage && icon.renderingMode != UIImageRenderingModeAlwaysTemplate &&
                icon.size.width >= 28 && icon.size.height >= 28) return;
        }
        if (PVHasGlassInside(v, 0)) return;
        if (PVSearchPromptIcon(v)) return;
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

void PVGlassHeader(UIViewController *vc) {
    PVGlassChatBar(vc);
    NSMutableSet<PVGlassLook *> *pills = objc_getAssociatedObject(vc, &kPillsKey);
    // A chat has the one capsule, so no round pills on top of it.
    if (!PVGlassHeaderOn() || PVXHasSearchGlass(vc) || PVIsChat(vc)) {
        for (PVGlassLook *p in pills) { PVRestoreControls(p); [p removeFromSuperview]; }
        [pills removeAllObjects];
        return;
    }
    if (!vc.isViewLoaded || PVIsContainer(vc)) return;
    if (vc.navigationController && vc.navigationController.topViewController != vc) return;
    UIWindow *w = vc.view.window;
    // Off screen or mid-transition: keep what is there rather than tearing it down.
    if (!w || vc.view.bounds.size.width < w.bounds.size.width * 0.9 || vc.view.bounds.size.height < 300) return;
    CFTimeInterval now = CACurrentMediaTime();
    NSNumber *lastT = objc_getAssociatedObject(vc, &kHeaderTimeKey);
    NSValue *lastS = objc_getAssociatedObject(vc, &kHeaderSizeKey);
    if (lastT && lastS && now - lastT.doubleValue < 0.08 && CGSizeEqualToSize(lastS.CGSizeValue, vc.view.bounds.size)) return;
    objc_setAssociatedObject(vc, &kHeaderTimeKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(vc, &kHeaderSizeKey, [NSValue valueWithCGSize:vc.view.bounds.size], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    PVGlassSay();
    CGFloat top = MAX(20.0, w.safeAreaInsets.top);

    NSMutableArray<UIControl *> *found = [NSMutableArray array];
    PVCollect(vc.view, w, top, NO, found, 0);
    UINavigationBar *bar = vc.navigationController.navigationBar;
    if (bar && !bar.hidden && vc.navigationController.topViewController == vc) {
        PVCollect(bar, w, top, NO, found, 0);
        UIView *content = PVBarContent(bar);
        if (content && content.superview != bar && ![content isDescendantOfView:vc.view])
            PVCollect(content,w,top,NO,found,0);
    }
#if !TARGET_OS_SIMULATOR
    static char kHdrLogKey;
    if (!objc_getAssociatedObject(vc, &kHdrLogKey)) {
        objc_setAssociatedObject(vc, &kHdrLogKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        PVLog(@"ui: glassHdr vc=%@ found=%lu top=%.0f bar=%d",
              NSStringFromClass(vc.class), (unsigned long)found.count, top, bar && !bar.hidden);
    }
#endif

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

    if (!pills) { pills = [NSMutableSet set]; objc_setAssociatedObject(vc, &kPillsKey, pills, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    NSMutableSet *used = [NSMutableSet set];
    for (NSArray<UIControl *> *g in groups) {
        UIControl *first = g.firstObject;
        UIView *sup = first.superview;
        CGRect u = first.frame;
        for (UIControl *c in g) u = CGRectUnion(u, c.frame);
        // Each pill belongs to the first button of its group, so it never jumps between buttons.
        PVGlassLook *p = objc_getAssociatedObject(first, &kCtrlPillKey);
        if (p && ![pills containsObject:p]) {
            if (p.superview && !p.hidden) {
                // Reclaim only if this VC now owns the top navigation bar; avoid stealing from active parent/child.
                if (sup != bar) continue;
            }
            [pills addObject:p];
            p.hidden = NO;
        }
        CGFloat h = MIN(40.0, MAX(34.0, u.size.height - 4));
        CGFloat wd = g.count == 1 ? MAX(h, MIN(u.size.width, 56.0)) : u.size.width + 8;
        CGRect f = CGRectMake(round(CGRectGetMidX(u) - wd / 2), round(CGRectGetMidY(u) - h / 2), round(wd), round(h));
        if (!p) {
            p = [[PVGlassLook alloc] initWithKind:PVGlassPill];
            p.tag = kPillTag;
            objc_setAssociatedObject(first, &kCtrlPillKey, p, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [pills addObject:p];
        }
        [used addObject:p];
        UIView *back = first;
        for (UIControl *c in g) if ([sup.subviews indexOfObject:c] < [sup.subviews indexOfObject:back]) back = c;
        [UIView performWithoutAnimation:^{
            // Keep zPosition non-negative so an opaque parent backing layer never buries the pill.
            p.layer.zPosition = 0.0;
            if (p.superview != sup || [sup.subviews indexOfObject:p] > [sup.subviews indexOfObject:back])
                [sup insertSubview:p belowSubview:back];
            if (!CGRectEqualToRect(p.frame, f)) p.frame = f;
            [p setRadius:h / 2];
            NSHashTable *ctrls = objc_getAssociatedObject(p, &kPillCtrlsKey);
            if (!ctrls) { ctrls = NSHashTable.weakObjectsHashTable; objc_setAssociatedObject(p, &kPillCtrlsKey, ctrls, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
            for (UIControl *c in g) {
                [ctrls addObject:c];
                if (!objc_getAssociatedObject(c, &kOrigZKey))
                    objc_setAssociatedObject(c, &kOrigZKey, @(c.layer.zPosition), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (c.layer.zPosition < 1.0) c.layer.zPosition = 1.0;
            }
        }];
    }
    // A button gone for good: its pill goes too. One that only failed the check for
    // a moment keeps its pill, hidden, instead of the pill being rebuilt (the flicker).
    // A pill is hidden only after its button has been missing for a while: a single
    // pass that misses it (mid-scroll, mid-layout) no longer makes it blink.
    static char kSeenKey;
    for (PVGlassLook *p in pills.allObjects) {
        if ([used containsObject:p]) {
            objc_setAssociatedObject(p, &kSeenKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (p.hidden) p.hidden = NO;
            continue;
        }
        if (p.superview.window) {
            NSNumber *seen = objc_getAssociatedObject(p, &kSeenKey);
            if (!p.hidden && (!seen || now - seen.doubleValue > 0.6)) p.hidden = YES;
            else if (!p.hidden) {
                // Look again once the grace time is over, in case nothing lays out meanwhile.
                __weak UIViewController *weakVC = vc;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    UIViewController *again = weakVC;
                    if (again.viewIfLoaded.window) PVGlassHeader(again);
                });
            }
            continue;
        }
        PVRestoreControls(p);
        [p removeFromSuperview];
        [pills removeObject:p];
    }
}

#pragma mark - Tab bar

static char kTabTitleKey;

static BOOL PVTabLookMatches(UITabBarAppearance *a, UITabBarAppearance *ref) {
    if (!a) return YES;
    if (a.backgroundImage || a.shadowImage) return NO;
    if ((a.backgroundEffect == nil) != (ref.backgroundEffect == nil)) return NO;
    UIColor *c = a.backgroundColor, *r = ref.backgroundColor;
    if (!c || !r) return (c == nil || CGColorGetAlpha(c.CGColor) < .01) == (r == nil || CGColorGetAlpha(r.CGColor) < .01);
    return [c isEqual:r];
}
static UITabBarAppearance *PVTabGlassCopy(UITabBarAppearance *a) {
    UITabBarAppearance *c = a ? [a copy] : [UITabBarAppearance new];
    [c configureWithDefaultBackground];   // iOS 26: the system's Liquid Glass bar; item colours stay
    c.shadowColor = UIColor.clearColor;
    return c;
}
/// iOS 26 draws the floating tab bar in Liquid Glass unless the app gives it a
/// solid look; Zalo does (solid dark on most tabs). Put the system glass back
/// each time Zalo sets its look again.
static void PVTabBarGlass(UITabBar *bar) {
    if (@available(iOS 26.0, *)) {
        if (!PVGlassHeaderOn()) return;
        static UITabBarAppearance *ref;
        if (!ref) { ref = [UITabBarAppearance new]; [ref configureWithDefaultBackground]; }
        if (!PVTabLookMatches(bar.standardAppearance, ref) || !PVTabLookMatches(bar.scrollEdgeAppearance, ref)) {
            bar.standardAppearance = PVTabGlassCopy(bar.standardAppearance);
            bar.scrollEdgeAppearance = PVTabGlassCopy(bar.scrollEdgeAppearance ?: bar.standardAppearance);
        }
        if (bar.backgroundImage) bar.backgroundImage = nil;
        if (bar.barTintColor) bar.barTintColor = nil;
        if (bar.backgroundColor && CGColorGetAlpha(bar.backgroundColor.CGColor) > .01) bar.backgroundColor = nil;
        if (!bar.translucent) bar.translucent = YES;
        // A solid plate Zalo laid under the items (its own view, not UIKit's).
        for (UIView *v in bar.subviews) {
            NSString *n = NSStringFromClass(v.class);
            if (v.hidden || [n hasPrefix:@"_"] || [n hasPrefix:@"UI"] || [v isKindOfClass:UIControl.class] ||
                v.bounds.size.width < bar.bounds.size.width * .9 || v.bounds.size.height < bar.bounds.size.height * .6) continue;
            BOOL plate = [v isKindOfClass:UIImageView.class] ||
                (v.backgroundColor && CGColorGetAlpha(v.backgroundColor.CGColor) > .45 && !v.subviews.count);
            if (plate) v.hidden = YES;
        }
    }
}

void PVGlassTabBar(UITabBar *bar) {
    PVTabBarGlass(bar);
    BOOL bare = [NSUserDefaults.standardUserDefaults boolForKey:PVGlassIconTabsKey];
    for (UITabBarItem *item in bar.items) {
        NSString *saved = objc_getAssociatedObject(item, &kTabTitleKey);
        if (bare) {
            if (!saved && item.title.length) objc_setAssociatedObject(item, &kTabTitleKey, item.title, OBJC_ASSOCIATION_COPY_NONATOMIC);
            if (item.title) item.title = nil;
        } else if (saved) {
            objc_setAssociatedObject(item, &kTabTitleKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
            item.title = saved;
        }
    }
}

#pragma mark - Scroll edge blur

static void PVHideEdge(UIScrollView *sv, SEL sel) {
    if (![sv respondsToSelector:sel]) return;
    id e = ((id (*)(id, SEL))objc_msgSend)(sv, sel);
    if (![e respondsToSelector:@selector(setHidden:)] || ![e respondsToSelector:@selector(isHidden)]) return;
    if (!((BOOL (*)(id, SEL))objc_msgSend)(e, @selector(isHidden))) ((void (*)(id, SEL, BOOL))objc_msgSend)(e, @selector(setHidden:), YES);
}

void PVGlassScrollView(UIScrollView *sv) {
    if (@available(iOS 26.0,*)) {
        if (![sv isKindOfClass:UITableView.class] && ![sv isKindOfClass:UICollectionView.class]) return;
        static char lastEdgeKey;
        NSNumber *last = objc_getAssociatedObject(sv,&lastEdgeKey);
        CFTimeInterval now = CACurrentMediaTime();
        if (last && now - last.doubleValue < .5) return;
        objc_setAssociatedObject(sv,&lastEdgeKey,@(now),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else return;
    PVHideEdge(sv, @selector(topEdgeEffect));
    PVHideEdge(sv, @selector(bottomEdgeEffect));
}
