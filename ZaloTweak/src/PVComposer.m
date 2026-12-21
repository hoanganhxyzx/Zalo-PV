// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVComposer.h"
#import <objc/runtime.h>
#import <objc/message.h>

NSString *const PVComposerGlassKey = @"pvx.glass.composer";
static char sessionKey;

static BOOL component(UIView *view) {
    return [NSStringFromClass(view.class) containsString:@"KBChatInput"];
}
BOOL PVComposerOwnsSurface(UIView *view) {
    for (int i=0; view && i<9; i++,view=view.superview) {
        if (component(view)) return YES;
        if ([view isKindOfClass:UITableViewCell.class] || [view isKindOfClass:UICollectionViewCell.class]) break;
    }
    return NO;
}
static BOOL visible(UIView *v) {
    return v.window && !v.hidden && v.alpha > .01 && v.userInteractionEnabled;
}
// Only search a visible chat's controls. Never walk message cells, text
// storage, the system keyboard, or another window.
static UIView *findField(UIView *v, int depth, BOOL inside, int *budget) {
    if (!v || depth < 0 || --*budget < 0 || !visible(v)) return nil;
    if (inside && [NSStringFromClass(v.class) containsString:@"HPGrowingTextView"] &&
        v.bounds.size.width >= 42 && v.bounds.size.height >= 28 &&
        CGRectIntersectsRect([v convertRect:v.bounds toView:v.window],v.window.bounds)) return v;
    if ([v isKindOfClass:UIScrollView.class] || [v isKindOfClass:UIControl.class] ||
        [v isKindOfClass:UINavigationBar.class] || [v isKindOfClass:UIVisualEffectView.class]) return nil;
    inside = inside || component(v);
    for (UIView *child in v.subviews.reverseObjectEnumerator) {
        UIView *field = findField(child,depth-1,inside,budget);
        if (field) return field;
        if (*budget <= 0) break;
    }
    return nil;
}
static UIView *fieldFor(UIViewController *chat) {
    UIView *body = chat.viewIfLoaded;
    if (!body.window) return nil;
    UINavigationController *nav = chat.navigationController;
    if (nav && nav.topViewController != chat) return nil;
    int budget = 96;
    UIView *field = findField(body,8,NO,&budget);
    if (!field && nav.viewIfLoaded.window == body.window) {
        budget = 112;
        field = findField(nav.viewIfLoaded,9,NO,&budget);
    }
    return field;
}

@interface PVComposerSession : NSObject
@property(nonatomic,weak) UIViewController *chat;
@end

@implementation PVComposerSession {
    __weak UIView *_field;
    UIVisualEffectView *_pane;
    NSMapTable<UIView *,UIColor *> *_colors;
    NSHashTable<UIView *> *_opaque;
    BOOL _pending, _stopped;
    NSUInteger _ticket;
}
- (void)restore {
    for (UIView *v in _colors.keyEnumerator.allObjects) {
        if ([v.backgroundColor isEqual:UIColor.clearColor]) {
            v.backgroundColor = [_colors objectForKey:v];
            if ([_opaque containsObject:v]) v.opaque = YES;
        }
    }
    [_colors removeAllObjects];
    [_opaque removeAllObjects];
    [_pane removeFromSuperview];
    _pane = nil;
    _field = nil;
}
- (void)stop {
    _stopped = YES;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self restore];
}
- (void)dealloc { [self stop]; }
- (void)clearNeutral:(UIView *)view {
    UIColor *color = view.backgroundColor;
    CGFloat red,green,blue,alpha;
    if (color && [[color resolvedColorWithTraitCollection:view.traitCollection] getRed:&red green:&green blue:&blue alpha:&alpha] &&
        alpha > .4 && MAX(red,MAX(green,blue)) - MIN(red,MIN(green,blue)) < .08) {
        [_colors setObject:color forKey:view];
        if (view.opaque) [_opaque addObject:view];
        view.backgroundColor = UIColor.clearColor;
        view.opaque = NO;
    }
}
- (void)clearEditor:(UIView *)view depth:(int)depth {
    NSString *name = NSStringFromClass(view.class);
    if (view == _field || [name hasSuffix:@"MyTextView"] || [name hasSuffix:@"HPTextViewInternal"])
        [self clearNeutral:view];
    if (depth <= 0 || [view isKindOfClass:UITextView.class] || [view isKindOfClass:UIControl.class]) return;
    for (UIView *child in view.subviews) [self clearEditor:child depth:depth-1];
}
- (void)update {
    if (_stopped) return;
    UIView *field = fieldFor(self.chat);
    UIView *host = field.superview;
    if (!host || ![NSUserDefaults.standardUserDefaults boolForKey:PVComposerGlassKey] ||
        UIAccessibilityIsReduceTransparencyEnabled() || [host isKindOfClass:UIStackView.class]) {
        [self restore]; return;
    }
    if (_field != field || _pane.superview != host) [self restore];
    if (!_pane) {
        Class glass = NSClassFromString(@"UIGlassEffect");
        UIVisualEffect *effect = nil;
        if ([glass respondsToSelector:@selector(effectWithStyle:)])
            effect = ((id(*)(id,SEL,NSInteger))objc_msgSend)(glass,@selector(effectWithStyle:),1);
        if (![effect isKindOfClass:UIVisualEffect.class])
            effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial];
        _pane = [[UIVisualEffectView alloc] initWithEffect:effect];
        _pane.userInteractionEnabled = NO;
        _pane.accessibilityElementsHidden = YES;
        _pane.clipsToBounds = YES;
        _pane.layer.cornerCurve = kCACornerCurveContinuous;
        _pane.layer.borderWidth = .65;
        _pane.layer.borderColor = [UIColor colorWithWhite:1 alpha:.24].CGColor;
        _pane.accessibilityIdentifier = @"PVComposerBackground";
        _field = field;
        _colors = [NSMapTable weakToStrongObjectsMapTable];
        _opaque = NSHashTable.weakObjectsHashTable;
    }
    // A sibling, never a child of the growing editor. Keep its native
    // subview indices, text, selection, gestures and responder untouched.
    NSArray *views = host.subviews;
    NSUInteger pos = [views indexOfObjectIdenticalTo:field];
    if (pos == NSNotFound) { [self restore]; return; }
    if (pos == 0 || views[pos-1] != _pane) [host insertSubview:_pane belowSubview:field];
    if (_pane.superview != host || !_pane.window) { [self restore]; return; }
    CGRect rect = [field convertRect:field.bounds toView:host];
    if (!CGRectEqualToRect(_pane.frame,rect)) _pane.frame = rect;
    CGFloat radius = MIN(20, CGRectGetHeight(rect)*.5);
    if (_pane.layer.cornerRadius != radius) _pane.layer.cornerRadius = radius;
    if (_pane.hidden) _pane.hidden = NO;
    [self clearEditor:field depth:4];
    // Two solid fills were still hiding the whole backdrop after the lens
    // was attached. Touch only those two wrappers, never keyboard contents.
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if ([d boolForKey:@"pvx.appwall"] || [d boolForKey:@"pvx.wall"]) {
        UIView *v = host;
        for (int i=0; v && i<6; ++i,v=v.superview) {
            NSString *name = NSStringFromClass(v.class);
            if ([name hasSuffix:@"KBToolbarView"] || [name hasSuffix:@"KBChatInputComponentView"])
                [self clearNeutral:v];
            if (component(v)) break;
        }
    }
}
- (BOOL)overlaps:(UIView *)button {
    UIView *field = _field ?: fieldFor(self.chat);
    if (!field || !button.window || field.window != button.window) return NO;
    CGRect r = [field convertRect:field.bounds toView:button.superview];
    return CGRectIntersectsRect(CGRectInset(r,-6,-6),button.frame);
}
- (void)schedule {
    if (_stopped || _pending) return;
    _pending = YES;
    __weak typeof(self) weak = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        PVComposerSession *s = weak;
        if (!s || s->_stopped) return;
        s->_pending = NO;
        [UIView performWithoutAnimation:^{ [s update]; }];
    });
}
- (void)changed:(NSNotification *)note {
    [self schedule];
    // One trailing pass after replacement / keyboard animation, never a timer loop.
    NSUInteger ticket = ++_ticket;
    __weak typeof(self) weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,350*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        PVComposerSession *s = weak;
        if (s && ticket == s->_ticket) [s schedule];
    });
}
- (void)start {
    for (NSString *name in @[UIKeyboardDidChangeFrameNotification,UIKeyboardDidHideNotification,
          UIApplicationDidBecomeActiveNotification,UIAccessibilityReduceTransparencyStatusDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed:) name:name object:nil];
    [self changed:nil];
}
@end

void PVComposerShow(UIViewController *chat) {
    PVComposerSession *s = objc_getAssociatedObject(chat,&sessionKey);
    if (s) { [s schedule]; return; }
    s = [PVComposerSession new];
    s.chat = chat;
    objc_setAssociatedObject(chat,&sessionKey,s,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [s start];
}
void PVComposerLayout(UIViewController *chat) {
    [(PVComposerSession *)objc_getAssociatedObject(chat,&sessionKey) schedule];
}
void PVComposerHide(UIViewController *chat) {
    [(PVComposerSession *)objc_getAssociatedObject(chat,&sessionKey) stop];
    objc_setAssociatedObject(chat,&sessionKey,nil,OBJC_ASSOCIATION_ASSIGN);
}
BOOL PVComposerOverlaps(UIView *button) {
    for (UIResponder *r=button.nextResponder; r; r=r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        UIViewController *vc = (id)r;
        if ([vc isKindOfClass:UINavigationController.class]) vc = ((UINavigationController *)vc).topViewController;
        PVComposerSession *s = objc_getAssociatedObject(vc,&sessionKey);
        if (s) return [s overlaps:button];
    }
    return NO;
}
