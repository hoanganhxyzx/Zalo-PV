// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVExtras.h"
#import "PVLog.h"
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

NSString *const PVInboxGlassKey = @"pvx.glass.inbox";
static char rootKey, listKey, chatKey, rowKey;
static NSHashTable<UIViewController *> *tabs, *chats;
static UIImage *appImage, *chatImage;
static NSUserDefaults *prefs(void) { return NSUserDefaults.standardUserDefaults; }
NSURL *PVXWallURL(void) {
    NSURL *docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *d = [docs URLByAppendingPathComponent:@"PVBusiness" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:d withIntermediateDirectories:YES attributes:nil error:nil];
    return [d URLByAppendingPathComponent:@"chat-wallpaper.jpg"];
}
NSURL *PVXWallVideoURL(void) {
    return [PVXWallURL().URLByDeletingLastPathComponent URLByAppendingPathComponent:@"chat-wallpaper.mp4"];
}
NSURL *PVXAppWallURL(void) {
    return [PVXWallURL().URLByDeletingLastPathComponent URLByAppendingPathComponent:@"app-wallpaper.jpg"];
}
NSURL *PVXAppWallVideoURL(void) {
    return [PVXWallURL().URLByDeletingLastPathComponent URLByAppendingPathComponent:@"app-wallpaper.mp4"];
}
static BOOL isList(UIView *v) {
    return [v isKindOfClass:UITableView.class] || [v isKindOfClass:UICollectionView.class];
}
// Tab roots and known native directory lists only. Never infer eligibility
// from the presence of a generic scroll view or a search label.
static BOOL tabPage(UIViewController *vc) {
    UITabBarController *tabs = vc.tabBarController;
    if (!tabs || [vc isKindOfClass:UINavigationController.class] || [vc isKindOfClass:UITabBarController.class]) return NO;
    UIViewController *ancestor = vc;
    for (int i = 0; i < 6 && ancestor; i++) {
        UIViewController *parent = ancestor.parentViewController;
        if (parent == tabs && [tabs.viewControllers containsObject:ancestor]) return YES;
        UINavigationController *nav = ancestor.navigationController;
        if (nav && nav.parentViewController == tabs && nav.viewControllers.firstObject == ancestor) return YES;
        if (!parent || [parent isKindOfClass:UINavigationController.class] || [parent isKindOfClass:UITabBarController.class]) break;
        ancestor = parent;
    }
    return NO;
}
static BOOL screenEligible(UIViewController *vc) {
    if (tabPage(vc)) return YES;
    UINavigationController *nav = vc.navigationController;
    if (!nav || nav.parentViewController != vc.tabBarController || !vc.tabBarController || nav.topViewController != vc) return NO;
    NSString *name = [NSStringFromClass(vc.class) componentsSeparatedByString:@"."].lastObject;
    return [@[@"ContactListViewController",@"FriendListViewController",@"GroupListViewController",
              @"ZSContactListViewController",@"ZSFriendListViewController",@"ZSGroupListViewController"] containsObject:name];
}
BOOL PVXListGlassActive(UIViewController *vc) {
    return screenEligible(vc) && [prefs() boolForKey:PVInboxGlassKey];
}

// Glass is a sibling BEHIND the content. Never put a tint, mask or blur over
// the table, its images, the user's avatar, or the interactive toolbar.
// Reuse one low-resolution sample per wallpaper for all panes. A clear
// effect can otherwise turn solid on a flat field or a masked scroll layer.
static UIImage *glassSample(UIImage *image) {
    if (!image || UIAccessibilityIsReduceTransparencyEnabled()) return nil;
    CGFloat longest = MAX(image.size.width,image.size.height);
    if (longest < 1) return nil;
    CGSize size = CGSizeMake(MAX(1,round(36*image.size.width/longest)),MAX(1,round(36*image.size.height/longest)));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = 1; format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context){
        CGContextSetInterpolationQuality(context.CGContext,kCGInterpolationHigh);
        [image drawInRect:(CGRect){CGPointZero,size}];
    }];
}
// Lightweight static frosted-glass panel for list rows. Avoids UIGlassEffect
// inside reusable cells (which replays its appear animation on every cell reuse
// and causes visible flickering and scroll stutter on iOS 26).
@interface PVPane : UIView
- (void)sample:(UIImage *)image inWall:(UIImageView *)wall;
@end
@implementation PVPane {
    CAGradientLayer *_glint;
}
- (instancetype)init {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.clipsToBounds = YES;
        self.opaque = NO;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 0.65;
        _glint = [CAGradientLayer layer];
        _glint.startPoint = CGPointMake(0.15, 0.0);
        _glint.endPoint = CGPointMake(0.25, 1.0);
        _glint.locations = @[@0, @0.28, @0.84, @1];
        [self.layer addSublayer:_glint];
        [self rim];
    }
    return self;
}
- (void)rim {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    self.backgroundColor = dark ? [UIColor colorWithWhite:0.06 alpha:0.56] : [UIColor colorWithWhite:1.0 alpha:0.68];
    self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:dark ? 0.22 : 0.72].CGColor;
    _glint.colors = @[(id)[UIColor colorWithWhite:1.0 alpha:dark ? 0.13 : 0.30].CGColor,
                      (id)[UIColor colorWithWhite:1.0 alpha:dark ? 0.04 : 0.08].CGColor,
                      (id)[UIColor colorWithWhite:1.0 alpha:0.01].CGColor,
                      (id)[UIColor colorWithWhite:1.0 alpha:dark ? 0.06 : 0.18].CGColor];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!CGRectEqualToRect(_glint.frame, self.bounds)) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        _glint.frame = self.bounds;
        [CATransaction commit];
    }
}
- (void)sample:(UIImage *)image inWall:(UIImageView *)wall {
    (void)image; (void)wall;
}
- (void)traitCollectionDidChange:(UITraitCollection *)prev {
    [super traitCollectionDidChange:prev];
    if (prev.userInterfaceStyle != self.traitCollection.userInterfaceStyle) [self rim];
}
@end

static void place(PVPane *panel, UIView *host, CGRect frame, CGFloat radius) {
    panel.layer.zPosition = 0.0;
    UIView *bgSub = nil;
    if ([host isKindOfClass:UINavigationBar.class]) {
        for (UIView *sub in host.subviews) {
            if ([NSStringFromClass(sub.class) containsString:@"BarBackground"]) { bgSub = sub; break; }
        }
    }
    if (panel.superview != host) {
        if (bgSub) [host insertSubview:panel aboveSubview:bgSub];
        else [host insertSubview:panel atIndex:0];
    } else if (!bgSub && ![host.subviews.firstObject isKindOfClass:PVPane.class]) {
        [host sendSubviewToBack:panel];
    }
    if (!CGRectEqualToRect(panel.frame,frame)) panel.frame = frame;
    if (panel.layer.cornerRadius != radius) panel.layer.cornerRadius = radius;
}

@interface PVLoopWallView : UIImageView
- (instancetype)initWithVideo:(NSURL *)url poster:(UIImage *)poster soften:(BOOL)soften;
- (void)stopLoop;
@end
@implementation PVLoopWallView {
    AVQueuePlayer *_player;
    AVPlayerLooper *_looper;
    AVPlayerLayer *_layer;
    UIView *_dim;
    BOOL _stopped;
}
- (instancetype)initWithVideo:(NSURL *)url poster:(UIImage *)poster soften:(BOOL)soften {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.image = poster;
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.contentMode = UIViewContentModeScaleAspectFill;
        self.clipsToBounds = YES;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
        _player = [AVQueuePlayer new];
        _player.muted = YES;
        _player.actionAtItemEnd = AVPlayerActionAtItemEndNone;
        _player.preventsDisplaySleepDuringVideoPlayback = NO;
        _looper = [AVPlayerLooper playerLooperWithPlayer:_player templateItem:item];
        _layer = [AVPlayerLayer playerLayerWithPlayer:_player];
        _layer.videoGravity = AVLayerVideoGravityResizeAspectFill;
        [self.layer addSublayer:_layer];
        if (soften) {
            _dim = [[UIView alloc] initWithFrame:self.bounds];
            _dim.userInteractionEnabled = NO;
            _dim.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
            _dim.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t){
                return t.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:0 alpha:.48] : [UIColor colorWithWhite:1 alpha:.54];
            }];
            [self addSubview:_dim];
        }
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(appPaused) name:UIApplicationDidEnterBackgroundNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(appActive) name:UIApplicationDidBecomeActiveNotification object:nil];
        if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) [_player play];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _layer.frame = self.bounds;
    [CATransaction commit];
    if (_dim && self.subviews.lastObject != _dim) [self bringSubviewToFront:_dim];
}
- (void)appPaused { [_player pause]; }
- (void)appActive { if (!_stopped && self.window) [_player play]; }
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!_stopped && self.window && UIApplication.sharedApplication.applicationState == UIApplicationStateActive) [_player play];
    else if (!self.window) [_player pause];
}
- (void)stopLoop {
    _stopped = YES;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_player pause];
    [_looper disableLooping];
    _layer.player = nil;
    _looper = nil;
    _player = nil;
}
- (void)dealloc { [self stopLoop]; }
@end

static UIImageView *backdrop(UIImage *image, NSURL *videoURL, BOOL soften) {
    if (videoURL && [NSFileManager.defaultManager fileExistsAtPath:videoURL.path]) {
        return [[PVLoopWallView alloc] initWithVideo:videoURL poster:image soften:soften];
    }
    UIImageView *view = [[UIImageView alloc] initWithFrame:CGRectZero];
    view.image = image;
    view.userInteractionEnabled = NO;
    view.accessibilityElementsHidden = YES;
    view.contentMode = UIViewContentModeScaleAspectFill;
    view.clipsToBounds = YES;
    view.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    if (soften) {
        UIView *dim = [[UIView alloc] initWithFrame:view.bounds];
        dim.userInteractionEnabled = NO;
        dim.autoresizingMask = UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
        dim.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t){
            return t.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:0 alpha:.48] : [UIColor colorWithWhite:1 alpha:.54];
        }];
        [view addSubview:dim];
    }
    return view;
}

@interface PVSurfaceState : NSObject
@property(nonatomic,weak) UIView *root;
@property(nonatomic,weak) UIScrollView *list;
@property(nonatomic,weak) UITabBar *bar;
@property(nonatomic,strong) CALayer *clip;
@property(nonatomic) CGFloat addedBottom, appliedBottom, baselineBottom;
@property(nonatomic) CFTimeInterval nextPass, nextDeep, nextShell;
@property(nonatomic) CGSize priorSize, shellSize;
@property(nonatomic) NSUInteger shellCount;
@property(nonatomic) CGPoint priorOffset;
@property(nonatomic) BOOL coalesced, deep;
@property(nonatomic) NSUInteger passCount;
- (void)fitTabBar;
- (void)detachList;
@property(nonatomic,strong) UIImageView *wall;
@property(nonatomic,strong) UIImage *sample;
@property(nonatomic,strong) UIView *previous;
@property(nonatomic,strong) PVPane *search,*tools;
@property(nonatomic,strong) NSMapTable<UIView *,UIColor *> *colors, *layerColors, *tints;
@property(nonatomic,strong) NSMapTable<CALayer *,id> *sublayerColors;
@property(nonatomic,strong) NSHashTable<UIView *> *hiddenBgs, *nonOpaque;
@property(nonatomic,strong) NSMapTable<UIView *,UIBackgroundConfiguration *> *configs;
@property(nonatomic,strong) NSHashTable<PVPane *> *rows;
@property(nonatomic) BOOL glassEnabled, updating;
@end
static BOOL neutralFor(UIColor *color, UITraitCollection *traits) {
    if (!color) return NO;
    UIColor *c = traits ? [color resolvedColorWithTraitCollection:traits] : color;
    CGFloat r=0,g=0,b=0,a=0,w=0;
    if ([c getRed:&r green:&g blue:&b alpha:&a]) {
        return a>.45 && MAX(r,MAX(g,b))-MIN(r,MIN(g,b))<.08;
    }
    if ([c getWhite:&w alpha:&a]) {
        return a>.45;
    }
    return NO;
}
static BOOL neutral(UIColor *color) { return neutralFor(color, nil); }
@implementation PVSurfaceState
- (instancetype)init {
    if ((self = [super init])) {
        _colors = NSMapTable.weakToStrongObjectsMapTable;
        _layerColors = NSMapTable.weakToStrongObjectsMapTable;
        _tints = NSMapTable.weakToStrongObjectsMapTable;
        _sublayerColors = NSMapTable.weakToStrongObjectsMapTable;
        _hiddenBgs = NSHashTable.weakObjectsHashTable;
        _nonOpaque = NSHashTable.weakObjectsHashTable;
        _configs = NSMapTable.weakToStrongObjectsMapTable;
        _rows = NSHashTable.weakObjectsHashTable;
    }
    return self;
}
- (void)clearPanel:(UIView *)view {
    if (!view || [view isKindOfClass:UIControl.class] || [view isKindOfClass:UIImageView.class] ||
        [view isKindOfClass:UILabel.class] || [view isKindOfClass:UIVisualEffectView.class]) return;
    UIColor *color = view.backgroundColor;
    if (neutralFor(color, view.traitCollection)) {
        if (![_colors objectForKey:view]) [_colors setObject:color forKey:view];
        view.backgroundColor = UIColor.clearColor;
        if (view.opaque) { [_nonOpaque addObject:view]; view.opaque = NO; }
    }
    CGColorRef backing = view.layer.backgroundColor;
    if (backing && CGColorGetAlpha(backing) > .45) {
        UIColor *fill = [UIColor colorWithCGColor:backing];
        if (neutralFor(fill, view.traitCollection)) {
            if (![_layerColors objectForKey:view]) [_layerColors setObject:fill forKey:view];
            view.layer.backgroundColor = nil;
        }
    }
    for (CALayer *sl in view.layer.sublayers) {
        if ([sl isKindOfClass:CATextLayer.class] || [sl.delegate isKindOfClass:UIView.class] || sl.hidden) continue;
        if (sl.backgroundColor && CGColorGetAlpha(sl.backgroundColor) > .45) {
            UIColor *sf = [UIColor colorWithCGColor:sl.backgroundColor];
            if (neutralFor(sf, view.traitCollection)) {
                if (![_sublayerColors objectForKey:sl]) [_sublayerColors setObject:sf forKey:sl];
                sl.backgroundColor = nil;
            }
        }
        if ([sl isKindOfClass:CAShapeLayer.class]) {
            CAShapeLayer *sh = (CAShapeLayer *)sl;
            if (sh.fillColor && CGColorGetAlpha(sh.fillColor) > .45) {
                UIColor *sf = [UIColor colorWithCGColor:sh.fillColor];
                if (neutralFor(sf, view.traitCollection)) sh.fillColor = nil;
            }
        }
    }
}
// Respect UIKit's own adjusted inset. Only supply the missing space and
// never replace the host's mask or resize its Auto Layout constraints.
- (void)fitTabBar {
    UIScrollView *list = self.list;
    UITabBar *bar = self.bar;
    if (!list) return;
    CGFloat overlap = 0;
    if (bar && bar.window && list.window == bar.window && !bar.hidden && bar.alpha > .05) {
        CGRect barRect = [bar convertRect:bar.bounds toView:list];
        if (CGRectIntersectsRect(barRect,list.bounds)) {
            CGFloat height = CGRectGetMaxY(list.bounds)-CGRectGetMinY(barRect);
            if (height > 0 && height < MIN(180,list.bounds.size.height*.45)) overlap = ceil(height)+3;
        }
    }
    UIEdgeInsets inset = list.contentInset;
    // Separate the app's inset from our contribution. UIKit may add or
    // remove a banner/keyboard while the bar is already accounted for.
    if (_addedBottom == 0) _baselineBottom = inset.bottom;
    else if (fabs(inset.bottom-_appliedBottom) > .5) {
        CGFloat delta = inset.bottom-_appliedBottom;
        _baselineBottom = inset.bottom < _addedBottom ? inset.bottom : _baselineBottom+delta;
    }
    CGFloat system = list.adjustedContentInset.bottom-inset.bottom;
    _addedBottom = MAX(0,overlap-system-_baselineBottom);
    _appliedBottom = _baselineBottom+_addedBottom;
    if (fabs(inset.bottom-_appliedBottom) > .5) {
        inset.bottom = _appliedBottom;
        list.contentInset = inset;
    }
    if (list.layer.mask && list.layer.mask != _clip) return;
    if (!overlap) {
        if (_clip && list.layer.mask == _clip) list.layer.mask = nil;
        return;
    }
    if (!_clip) {
        _clip = [CALayer layer];
        _clip.backgroundColor = UIColor.blackColor.CGColor;
    }
    CGRect frame = list.bounds;
    frame.size.height -= overlap;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!CGRectEqualToRect(_clip.frame,frame)) _clip.frame = frame;
    if (list.layer.mask != _clip) list.layer.mask = _clip;
    [CATransaction commit];
}
- (void)detachList {
    if (_clip && _list.layer.mask == _clip) _list.layer.mask = nil;
    _clip = nil;
    UIEdgeInsets inset = _list.contentInset;
    if (_addedBottom > 0 && fabs(inset.bottom-_appliedBottom)<.5) {
        inset.bottom = MAX(0,_baselineBottom);
        _list.contentInset = inset;
    }
    _addedBottom = 0;
    if (_list && objc_getAssociatedObject(_list,&listKey) == self) objc_setAssociatedObject(_list,&listKey,nil,OBJC_ASSOCIATION_ASSIGN);
}
- (void)reset {
    _updating = YES;
    [self detachList];
    if (_wall && isList(_root) && [(id)_root backgroundView] == _wall) [(id)_root setBackgroundView:_previous];
    if ([_wall isKindOfClass:PVLoopWallView.class]) [(PVLoopWallView *)_wall stopLoop];
    [_wall removeFromSuperview]; [_search removeFromSuperview]; [_tools removeFromSuperview];
    for (PVPane *p in _rows.allObjects) {
        if (p.superview) objc_setAssociatedObject(p.superview,&rowKey,nil,OBJC_ASSOCIATION_ASSIGN);
        [p removeFromSuperview];
    }
    for (UIView *v in _configs.keyEnumerator.allObjects) {
        UIBackgroundConfiguration *cfg = [(id)v backgroundConfiguration];
        if ([cfg.backgroundColor isEqual:UIColor.clearColor] && !cfg.customView && !cfg.image)
            [(id)v setBackgroundConfiguration:[_configs objectForKey:v]];
    }
    for (UIView *v in _layerColors.keyEnumerator.allObjects)
        if (!v.layer.backgroundColor) v.layer.backgroundColor = [_layerColors objectForKey:v].CGColor;
    for (UIView *v in _colors.keyEnumerator.allObjects)
        if ([v.backgroundColor isEqual:UIColor.clearColor]) v.backgroundColor = [_colors objectForKey:v];
    for (CALayer *sl in _sublayerColors.keyEnumerator.allObjects)
        if (!sl.backgroundColor) sl.backgroundColor = ((UIColor *)[_sublayerColors objectForKey:sl]).CGColor;
    for (UIView *v in _hiddenBgs.allObjects) v.hidden = NO;
    for (UIView *v in _nonOpaque.allObjects) v.opaque = YES;
    for (UIView *v in _tints.keyEnumerator.allObjects)
        v.tintColor = [_tints objectForKey:v];
}
@end

static BOOL plainEmptyView(UIView *v) {
    return v && [v isMemberOfClass:UIView.class] && !v.subviews.count && !v.layer.contents;
}
void PVXApplyChatWallpaper(UIViewController *chat) {
    if (!chat.isViewLoaded) return;
    if (!chats) chats = NSHashTable.weakObjectsHashTable;
    [chats addObject:chat];
    BOOL own = [prefs() boolForKey:@"pvx.wall"];
    if (!own && ![prefs() boolForKey:@"pvx.appwall"]) return;
    if (own && !chatImage) chatImage = [UIImage imageWithContentsOfFile:PVXWallURL().path];
    if (!own && !appImage) appImage = [UIImage imageWithContentsOfFile:PVXAppWallURL().path];
    UIImage *picture = own ? chatImage : appImage;
    NSURL *videoURL = own ? PVXWallVideoURL() : PVXAppWallVideoURL();
    BOOL hasVideo = [NSFileManager.defaultManager fileExistsAtPath:videoURL.path];
    if (!picture && !hasVideo) return;
    UITableView *table = [chat isKindOfClass:UITableViewController.class] ? ((UITableViewController *)chat).tableView : nil;
    if (!table && [chat respondsToSelector:@selector(tableView)]) {
        id candidate = [(UITableViewController *)chat tableView];
        if ([candidate isKindOfClass:UITableView.class]) table = candidate;
    }
    if (!table) for (UIView *v in chat.view.subviews) if ([v isKindOfClass:UITableView.class]) { table = (id)v; break; }
    if (!table) return;
    PVSurfaceState *old = objc_getAssociatedObject(chat,&chatKey);
    if (table.backgroundView && table.backgroundView != old.wall && !plainEmptyView(table.backgroundView)) return;
    if (old && old.root == table && table.backgroundView == old.wall) return;
    [old reset];
    PVSurfaceState *state = [PVSurfaceState new];
    state.root = table; state.previous = table.backgroundView;
    state.wall = backdrop(picture,hasVideo ? videoURL : nil,[prefs() boolForKey:own ? @"pvx.walldim" : @"pvx.appwalldim"]);
    objc_setAssociatedObject(chat,&chatKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [state clearPanel:table];
    table.backgroundView = state.wall;
}

// Only the large, vertical, primary list. Never walk into an avatar carousel,
// a search result overlay or the contents of a row to clear its background.
static UIScrollView *mainList(UIView *v, CGSize size, int depth) {
    if (v.hidden || depth > 6 || v.bounds.size.width < size.width*.78 || v.bounds.size.height < size.height*.38) return nil;
    if (isList(v)) return (id)v;
    if ([v isKindOfClass:UIScrollView.class] || [NSStringFromClass(v.class) containsString:@"WebView"]) return nil;
    if ([v isKindOfClass:UIControl.class] || [v isKindOfClass:UIImageView.class] ||
        [v isKindOfClass:UIVisualEffectView.class] || [v isKindOfClass:UILabel.class]) return nil;
    for (UIView *sub in v.subviews) {
        UIScrollView *found = mainList(sub,size,depth+1);
        if (found) return found;
    }
    return nil;
}

// Only neutral, full-width structural containers are cleared. Never walk
// through badges, artwork, avatar views, switches or a nested scrolling feed.
static void clearShells(PVSurfaceState *s, UIView *host, CGFloat width, int depth) {
    if (!host || width < 100 || depth > 6) return;
    for (UIView *v in host.subviews) {
        if (v.hidden || v.bounds.size.width < width*.78 || v.bounds.size.height < 36 ||
            v.layer.contents ||
            (v.layer.cornerRadius > 0 && v.layer.shadowOpacity > 0) ||
            [v isKindOfClass:PVPane.class] ||
            [v isKindOfClass:UIImageView.class] || [v isKindOfClass:UILabel.class] ||
            [v isKindOfClass:UIControl.class] || [v isKindOfClass:UIVisualEffectView.class] ||
            [v isKindOfClass:UIScrollView.class] || [v isKindOfClass:UINavigationBar.class] ||
            [v isKindOfClass:UITabBar.class] || [v isKindOfClass:UIToolbar.class]) continue;
        [s clearPanel:v];
        clearShells(s,v,width,depth+1);
    }
}
static void tile(PVSurfaceState *state, UIView *content, BOOL show) {
    if (!content) return;
    PVPane *panel = objc_getAssociatedObject(content,&rowKey);
    CGFloat h = content.bounds.size.height;
    if (!show || !state.glassEnabled || h < 35 || content.bounds.size.width < 120) {
        if (panel && !panel.hidden) panel.hidden = YES;
        return;
    }
    if (!panel) {
        panel = [PVPane new];
        objc_setAssociatedObject(content,&rowKey,panel,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![state.rows containsObject:panel]) [state.rows addObject:panel];
    if (panel.hidden) panel.hidden = NO;
    CGFloat margin = MIN(7,MAX(0,(content.bounds.size.width-150)*.04));
    place(panel,content,CGRectInset(content.bounds,margin,2.5),MIN(22,(h-5)/2));
    [panel sample:state.sample inWall:state.wall];
}
static BOOL containsOtherPane(UIView *host, int depth) {
    if (depth > 2) return NO;
    for (UIView *v in host.subviews) {
        if (v.hidden || [v isKindOfClass:UIImageView.class] || [v isKindOfClass:UILabel.class] || [v isKindOfClass:UIControl.class]) continue;
        if ([v isKindOfClass:PVPane.class] && v == objc_getAssociatedObject(host,&rowKey) && !depth) continue;
        if ([v isKindOfClass:UIVisualEffectView.class] || [v isKindOfClass:UIScrollView.class]) return YES;
        if (containsOtherPane(v,depth+1)) return YES;
    }
    return NO;
}
static void decorateHeader(PVSurfaceState *state, UIView *header) {
    if (!header || header.hidden || [header isKindOfClass:UIImageView.class] ||
        [header isKindOfClass:UILabel.class] || [header isKindOfClass:UIControl.class] ||
        [header isKindOfClass:UIScrollView.class] || [header isKindOfClass:UIVisualEffectView.class]) return;
    if (header.layer.cornerRadius > 0 || header.layer.contents || header.layer.shadowOpacity > 0) return;
    [state clearPanel:header];
    UIView *content = [header isKindOfClass:UITableViewHeaderFooterView.class] ?
        ((UITableViewHeaderFooterView *)header).contentView : header;
    [state clearPanel:content];
    clearShells(state,content,content.bounds.size.width,0);
    BOOL profile = content.bounds.size.height >= 100 && content.bounds.size.height <= 285 &&
        [state.list isKindOfClass:UITableView.class] && ((UITableView *)state.list).tableHeaderView == header;
    if (profile && ![state.search isDescendantOfView:header] && !containsOtherPane(content,0)) tile(state,content,YES);
}
static void decorateRows(PVSurfaceState *state, UIView *parent, int depth) {
    for (UIView *cell in parent.subviews) {
        if (cell.hidden || cell == state.wall || [cell isKindOfClass:PVPane.class]) continue;
        if ([cell isKindOfClass:UITableViewHeaderFooterView.class]) {
            decorateHeader(state,cell); continue;
        }
        if (![cell isKindOfClass:UITableViewCell.class] && ![cell isKindOfClass:UICollectionViewCell.class]) {
            if (depth < 2 && cell.bounds.size.width >= state.list.bounds.size.width*.72 &&
                ![cell isKindOfClass:UIScrollView.class] && ![cell isKindOfClass:UIControl.class] &&
                ![cell isKindOfClass:UIImageView.class] && ![cell isKindOfClass:UIVisualEffectView.class])
                decorateRows(state,cell,depth+1);
            continue;
        }
        UIView *content = [(id)cell contentView];
        CGFloat w = content.bounds.size.width, h = content.bounds.size.height;
        BOOL full = cell.bounds.size.width >= state.list.bounds.size.width*.65 || w >= state.list.bounds.size.width*.7;
        if (!full || h < 35 || h > 135 || content.layer.cornerRadius > 0) { tile(state,content,NO); continue; }
        BOOL selected = [(id)cell isSelected] || [(id)cell isHighlighted];
        PVPane *existing = objc_getAssociatedObject(content,&rowKey);
        CGFloat fastMargin = MIN(7,MAX(0,(w-150)*.04));
        if (existing && !existing.hidden && existing.superview == content &&
            CGRectEqualToRect(existing.frame,CGRectInset(content.bounds,fastMargin,2.5))) {
            if (selected) { tile(state,content,NO); }
            continue;
        }
        if (selected) { tile(state,content,NO); continue; }
        UIBackgroundConfiguration *config = [(id)cell backgroundConfiguration];
        if (config.customView || config.image || config.visualEffect || containsOtherPane(content,0)) {
            tile(state,content,NO); continue;
        }
        if (config && !config.customView && !config.image && !config.visualEffect &&
            (!config.backgroundColor || neutral(config.backgroundColor))) {
            if (![state.configs objectForKey:cell]) [state.configs setObject:[config copy] forKey:cell];
            UIBackgroundConfiguration *copy = [config copy];
            copy.backgroundColor = UIColor.clearColor;
            [(id)cell setBackgroundConfiguration:copy];
        }
        [state clearPanel:cell];
        [state clearPanel:content];
        UIView *bg = [(id)cell backgroundView];
        if (bg && ![bg isKindOfClass:UIImageView.class] && ![bg isKindOfClass:UIVisualEffectView.class]) {
            [state clearPanel:bg]; clearShells(state,bg,w,0);
        }
        // Hide Zalo's private neutral *Background* subviews (ZaloLiquidGlass technique).
        for (UIView *sub in cell.subviews) {
            if (sub == content || sub.hidden || [sub isKindOfClass:PVPane.class]) continue;
            if ([NSStringFromClass(sub.class) containsString:@"Background"] &&
                sub.bounds.size.width >= w*.78 && sub.bounds.size.height >= h*.7) {
                [state.hiddenBgs addObject:sub];
                sub.hidden = YES;
            }
        }
        clearShells(state,content,w,0);
        tile(state,content,YES);
    }
}
void PVXWallList(UIScrollView *sv) {
    PVSurfaceState *state = objc_getAssociatedObject(sv,&listKey);
    if (!state || state.updating || state.list != sv || ![sv isDescendantOfView:state.root]) return;
    state.updating = YES;
    CFTimeInterval now = CACurrentMediaTime();
    BOOL moving = sv.dragging || sv.decelerating || !CGPointEqualToPoint(sv.contentOffset,state.priorOffset);
    BOOL resized = !CGSizeEqualToSize(state.priorSize,sv.bounds.size);
    if (!resized && now < state.nextPass && fabs(sv.contentInset.bottom-state.appliedBottom)<.5) {
        // The mask follows scrolling every frame. Row work is coalesced,
        // including a trailing pass even if scrolling stops immediately.
        if (state.clip && state.clip == sv.layer.mask && !CGPointEqualToPoint(state.clip.frame.origin,sv.bounds.origin)) {
            [CATransaction begin]; [CATransaction setDisableActions:YES];
            CGRect f = state.clip.frame; f.origin = sv.bounds.origin; state.clip.frame = f;
            [CATransaction commit];
        }
        if (!state.coalesced) {
            state.coalesced = YES;
            __weak UIScrollView *weakList = sv;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((state.nextPass-now)*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                state.coalesced = NO;
                UIScrollView *current = weakList;
                if (current && objc_getAssociatedObject(current,&listKey) == state) PVXWallList(current);
            });
        }
        state.updating = NO; return;
    }
    state.nextPass = now+1.0/30.0;
    state.deep = resized || !moving || now>=state.nextDeep;
    if (state.deep) state.nextDeep = now+.20;
    state.priorSize = sv.bounds.size;
    state.priorOffset = sv.contentOffset;
    state.passCount++;
    [state fitTabBar];
    [state clearPanel:sv];
    if (state.deep && [sv isKindOfClass:UITableView.class]) {
        UITableView *table = (id)sv;
        decorateHeader(state,table.tableHeaderView);
        decorateHeader(state,table.tableFooterView);
    }
    if (isList(sv)) {
        UIView *background = [(id)sv backgroundView];
        if (background && background != state.wall && [background isMemberOfClass:UIView.class] && !background.subviews.count && !background.layer.contents) {
            [state clearPanel:background];
            clearShells(state,background,sv.bounds.size.width,0);
        }
        decorateRows(state,sv,0);
    }
    state.updating = NO;
}

// Never draw a second field around the native back / editing / QR strip.
static __weak UITextField *editingSearch;
static BOOL nativeInput(UIView *v, int level) {
    if (!v || level>8 || v.hidden || v.alpha < .05 || [v isKindOfClass:UIScrollView.class] ||
        [v isKindOfClass:UIImageView.class] || [v isKindOfClass:PVPane.class] ||
        [v isKindOfClass:UITableViewCell.class] || [v isKindOfClass:UICollectionViewCell.class]) return NO;
    if ([v isKindOfClass:UITextField.class] || [v isKindOfClass:UISearchBar.class] || [v isKindOfClass:UITextView.class]) return YES;
    for (UIView *child in v.subviews) if (nativeInput(child,level+1)) return YES;
    return NO;
}
static BOOL hasTopTextInput(UIView *v, UIWindow *w, int level) {
    if (!v || !w || level>8 || v.hidden || v.alpha < .05 || [v isKindOfClass:PVPane.class] ||
        [v isKindOfClass:UIImageView.class] || [v isKindOfClass:UITableViewCell.class] ||
        [v isKindOfClass:UICollectionViewCell.class]) return NO;
    if ([v isKindOfClass:UITextField.class] || [v isKindOfClass:UISearchBar.class]) {
        CGRect r = [v convertRect:v.bounds toView:w];
        if (!CGRectIsEmpty(r) && CGRectGetMidY(r) <= w.safeAreaInsets.top + 100) return YES;
    }
    if ([v isKindOfClass:UIScrollView.class] && ![v isKindOfClass:UISearchBar.class]) return NO;
    for (UIView *child in v.subviews) if (hasTopTextInput(child,w,level+1)) return YES;
    return NO;
}
static void watchSearch(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:UITextFieldTextDidBeginEditingNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){
            UITextField *field = note.object;
            UIWindow *w = field.window;
            if (!w || CGRectGetMidY([field convertRect:field.bounds toView:w]) > w.safeAreaInsets.top+100) return;
            editingSearch = field;
            for (UIViewController *vc in tabs.allObjects) if (vc.viewIfLoaded.window == w) {
                PVSurfaceState *state = objc_getAssociatedObject(vc,&rootKey);
                [state.search removeFromSuperview]; [state.tools removeFromSuperview];
                [vc.view setNeedsLayout];
            }
            [w.rootViewController.viewIfLoaded setNeedsLayout];
        }];
        [center addObserverForName:UITextFieldTextDidEndEditingNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){
            if (note.object != editingSearch) return;
            editingSearch = nil;
            dispatch_async(dispatch_get_main_queue(),^{
                for (UIViewController *vc in tabs.allObjects)
                    if (vc.viewIfLoaded.window) [vc.view setNeedsLayout];
            });
        }];
    });
}
BOOL PVXSearchIsEditing(UIViewController *vc) {
    UIWindow *w = vc.viewIfLoaded.window;
    if (!w) return NO;
    if (editingSearch && editingSearch.window == w && editingSearch.isFirstResponder) return YES;
    return hasTopTextInput(vc.viewIfLoaded, w, 0);
}
// Only a passive search prompt in the top strip is eligible for added glass.
static UIView *searchHost(UIView *v, CGFloat width, int depth) {
    if (!v || depth > 5 || v.hidden || [v isKindOfClass:PVPane.class] || [v isKindOfClass:UIImageView.class]) return nil;
    if ([v isKindOfClass:UIScrollView.class] && ![v isKindOfClass:UISearchBar.class]) return nil;
    if ([v isKindOfClass:UISearchBar.class] || [v isKindOfClass:UITextField.class]) return nil;
    NSString *label = [v isKindOfClass:UILabel.class] ? ((UILabel *)v).text :
        [v isKindOfClass:UITextField.class] ? ((UITextField *)v).placeholder :
        [v isKindOfClass:UIButton.class] ? ((UIButton *)v).currentTitle : nil;
    NSString *text = [label.lowercaseString stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([text isEqual:@"tìm kiếm"] || [text isEqual:@"search"]) {
        if (v.window && CGRectGetMidY([v convertRect:v.bounds toView:v.window]) > v.window.safeAreaInsets.top + 78) return nil;
        UIView *host = v.superview;
        while (host && host.bounds.size.height <= 112) {
            if (host.bounds.size.width >= width*.84 && host.bounds.size.height >= 34 &&
                ![host isKindOfClass:UIVisualEffectView.class] && ![host isKindOfClass:UIStackView.class]) return host;
            host = host.superview;
        }
        return nil;
    }
    for (UIView *sub in v.subviews) {
        UIView *hit = searchHost(sub,width,depth+1);
        if (hit) return hit;
    }
    return nil;
}

static UIColor *barAccent;
static void applySearch(UIViewController *vc, PVSurfaceState *state) {
    CGFloat w = vc.view.bounds.size.width;
    UIView *host = searchHost(vc.view,w,0);
    if (!host && vc.navigationController.topViewController == vc)
        host = searchHost(vc.navigationController.navigationBar,w,0);

    if (!host || host.bounds.size.width < 265 || PVXSearchIsEditing(vc) || nativeInput(host,0)) {
        [state.search removeFromSuperview]; [state.tools removeFromSuperview]; return;
    }
    if (![host isKindOfClass:UINavigationBar.class]) {
        [state clearPanel:host];
        clearShells(state,host,host.bounds.size.width,0);
    }
    CGFloat height = MIN(44,host.bounds.size.height-4);
    CGFloat y = host.bounds.size.height-height-2;
    CGFloat width = host.bounds.size.width;
    if (!state.search) { state.search = [PVPane new]; state.tools = [PVPane new]; }
    // Keep the native controls and hit areas exactly where the app laid them out.
    CGFloat tail = 0;
    for (UIView *child in host.subviews) {
        if (child.hidden || ![child isKindOfClass:UIControl.class] || [child isKindOfClass:UITextField.class] ||
            child.bounds.size.width > 64 || child.bounds.size.width < 20) continue;
        if (CGRectGetMidX(child.frame) > width*.72 && child.bounds.size.height >= 16) {
            tail = MAX(tail,width-CGRectGetMinX(child.frame)+5);
            if (barAccent && [child isKindOfClass:UIButton.class] && ![child.tintColor isEqual:barAccent]) {
                UIImage *icon = ((UIButton *)child).currentImage;
                if (icon.isSymbolImage || icon.renderingMode == UIImageRenderingModeAlwaysTemplate) {
                    if (![state.tints objectForKey:child] && child.tintColor) [state.tints setObject:child.tintColor forKey:child];
                    child.tintColor = barAccent;
                }
            }
        }
    }
    tail = tail > 0 && tail <= 134 ? MAX(50,tail) : 0;
    place(state.search,host,CGRectMake(6,y,width-12-tail,height),height/2);
    if (tail) place(state.tools,host,CGRectMake(width-tail,y,tail-6,height),height/2);
    else [state.tools removeFromSuperview];
    [state.search sample:state.sample inWall:state.wall];
    if (tail) [state.tools sample:state.sample inWall:state.wall];
}

static void pvMakeNavBarClear(UINavigationBar *navBar) {
    if (!navBar) return;
    static char kNavClearedKey;
    if (!objc_getAssociatedObject(navBar, &kNavClearedKey)) {
        objc_setAssociatedObject(navBar, &kNavClearedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UINavigationBarAppearance *app = [UINavigationBarAppearance new];
        [app configureWithTransparentBackground];
        app.shadowColor = UIColor.clearColor;
        navBar.standardAppearance = app;
        navBar.scrollEdgeAppearance = app;
        navBar.compactAppearance = app;
        navBar.translucent = YES;
    }
    if (neutralFor(navBar.backgroundColor, navBar.traitCollection)) {
        navBar.backgroundColor = UIColor.clearColor;
        navBar.opaque = NO;
    }
    for (UIView *sub in navBar.subviews) {
        NSString *cls = NSStringFromClass(sub.class);
        if ([cls containsString:@"BarBackground"] || [cls containsString:@"Background"]) {
            if (neutralFor(sub.backgroundColor, sub.traitCollection)) {
                sub.backgroundColor = UIColor.clearColor;
                sub.opaque = NO;
            }
            for (UIView *child in sub.subviews) {
                if ([child isKindOfClass:UIVisualEffectView.class] && child.bounds.size.width >= navBar.bounds.size.width * .7) {
                    child.hidden = YES;
                } else if (![child isKindOfClass:UIControl.class] && ![child isKindOfClass:UILabel.class] &&
                           neutralFor(child.backgroundColor, child.traitCollection)) {
                    child.backgroundColor = UIColor.clearColor;
                    child.opaque = NO;
                }
            }
        }
    }
}
void PVXApplyAppWallpaper(UIViewController *vc) {
    if (!vc.isViewLoaded || !screenEligible(vc) || vc.view.bounds.size.width < 250 || vc.view.bounds.size.height < 230) return;
    if ([chats containsObject:vc]) return;
    static UIColor *accent;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSString *hex = [prefs() stringForKey:@"pvx.accent"];
        unsigned rgb = 0;
        if (hex.length == 6 && [[NSScanner scannerWithString:hex] scanHexInt:&rgb])
            accent = [UIColor colorWithRed:((rgb>>16)&255)/255. green:((rgb>>8)&255)/255. blue:(rgb&255)/255. alpha:1];
    });
    if (accent) {
        barAccent = accent;
        UITabBar *bar = vc.tabBarController.tabBar;
        if (![bar.tintColor isEqual:accent]) bar.tintColor = accent;
        UINavigationBar *nav = vc.navigationController.navigationBar;
        if (nav && ![nav.tintColor isEqual:accent]) nav.tintColor = accent;
    }
    UIView *root = vc.view;
    UIScrollView *list = mainList(root,root.bounds.size,0);
    BOOL tab = vc.tabBarController && (vc.parentViewController == vc.tabBarController ||
        vc.navigationController.viewControllers.firstObject == vc);
    if (!list && !tab) return;
    if (isList(root) && [(id)root backgroundView] && !plainEmptyView([(id)root backgroundView]) && !objc_getAssociatedObject(vc,&rootKey)) return;
    if (!tabs) { tabs = NSHashTable.weakObjectsHashTable; watchSearch(); }
    [tabs addObject:vc];
    BOOL glassEnabled = PVXListGlassActive(vc);
    BOOL hasAppWall = [prefs() boolForKey:@"pvx.appwall"];
    BOOL hasAppVideo = hasAppWall && [NSFileManager.defaultManager fileExistsAtPath:PVXAppWallVideoURL().path];
    if (hasAppWall && !appImage) appImage = [UIImage imageWithContentsOfFile:PVXAppWallURL().path];
    if (!glassEnabled && !appImage && !hasAppVideo) return;
    PVSurfaceState *s = objc_getAssociatedObject(vc,&rootKey);
    if (s && !s.updating && (s.root != root || (s.list && list && s.list != list))) {
        [s reset]; s = nil;
    }
    if (!s) {
        s = [PVSurfaceState new]; s.root = root; s.glassEnabled = glassEnabled;
        objc_setAssociatedObject(vc,&rootKey,s,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (s.updating) return;
    s.updating = YES;
    if ((appImage || hasAppVideo) && !s.wall) {
        if (glassEnabled && appImage) s.sample = glassSample(appImage);
        s.wall = backdrop(appImage,hasAppVideo ? PVXAppWallVideoURL() : nil,[prefs() boolForKey:@"pvx.appwalldim"]);
        if (isList(root)) {
            s.previous = [(id)root backgroundView];
            [(id)root setBackgroundView:s.wall];
        } else [root insertSubview:s.wall atIndex:0];
    }
    if (s.wall && isList(root) && ![(id)root backgroundView]) [(id)root setBackgroundView:s.wall];
    if (s.wall && !isList(root)) {
        if (root.subviews.firstObject != s.wall) [root sendSubviewToBack:s.wall];
        if (!CGRectEqualToRect(s.wall.frame,root.bounds)) s.wall.frame = root.bounds;
    }
    s.bar = vc.tabBarController.tabBar;
    if (list && list != s.list) {
        if (s.list) [s detachList];
        s.list = list;
        objc_setAssociatedObject(list,&listKey,s,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (s.wall) {
        [s clearPanel:root];
        if (vc.navigationController.topViewController == vc && tabPage(vc))
            pvMakeNavBarClear(vc.navigationController.navigationBar);
        // Also clear any custom non-UINavigationBar top strip (e.g. Zalo's #222222 header bar).
        CGFloat topLimit = (root.window ? root.window.safeAreaInsets.top : 48.0) + 64.0;
        for (UIView *sub in root.subviews) {
            if (sub.hidden || sub == s.wall || sub == list || [sub isKindOfClass:PVPane.class] ||
                [sub isKindOfClass:UITabBar.class] || [sub isKindOfClass:UILabel.class] ||
                [sub isKindOfClass:UIImageView.class] || [sub isKindOfClass:UIControl.class]) continue;
            if (sub.frame.origin.y <= topLimit && sub.bounds.size.width >= root.bounds.size.width * 0.85 &&
                sub.bounds.size.height >= 34.0 && sub.bounds.size.height <= 130.0) {
                [s clearPanel:sub];
                clearShells(s, sub, root.bounds.size.width, 0);
            }
        }
        CFTimeInterval shellNow = CACurrentMediaTime();
        BOOL shellChanged = !CGSizeEqualToSize(s.shellSize,root.bounds.size) || s.shellCount != root.subviews.count;
        if (![root isKindOfClass:UIScrollView.class] && (shellChanged || shellNow >= s.nextShell)) {
            s.shellSize = root.bounds.size;
            s.shellCount = root.subviews.count;
            s.nextShell = shellNow + 0.35;
            clearShells(s,root,root.bounds.size.width,0);
        }
    }
    if (list) for (UIView *v = list.superview; v && v != root && [v isDescendantOfView:root]; v = v.superview)
        if (v.bounds.size.width >= root.bounds.size.width*.78) [s clearPanel:v];

    if (glassEnabled && tabPage(vc)) applySearch(vc,s);
#if !TARGET_OS_SIMULATOR
    static char loggedKey;
    if (!objc_getAssociatedObject(vc, &loggedKey)) {
        objc_setAssociatedObject(vc, &loggedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        PVLog(@"ui: tab=%@ appwall=%d glass=%d wall=%d nav=%@ list=%@ search=%d edit=%d",
              NSStringFromClass(vc.class), [prefs() boolForKey:@"pvx.appwall"], glassEnabled, s.wall != nil,
              vc.navigationController.navigationBar ? NSStringFromClass(vc.navigationController.navigationBar.class) : @"-",
              list ? NSStringFromClass(list.class) : @"-",
              s.search.superview != nil, PVXSearchIsEditing(vc));
    }
#endif
    s.updating = NO;
    if (list) PVXWallList(list);
}

BOOL PVXHasSearchGlass(UIViewController *vc) {
    PVSurfaceState *state = objc_getAssociatedObject(vc,&rootKey);
    return state.search.superview != nil || (PVXListGlassActive(vc) && tabPage(vc) && vc.viewIfLoaded.bounds.size.width < 265);
}

// Look for a free rectangle, never stack the PV shortcut over a native action.
static BOOL freeSlot(UIView *host, UIButton *button, CGRect rect, int depth) {
    if (!CGRectContainsRect(host.bounds,rect) && depth==0) return NO;
    for (UIView *v in host.subviews) {
        if (v == button || v.hidden || v.alpha < .05 || [v isKindOfClass:PVPane.class] ||
            !CGRectIntersectsRect(rect,v.frame)) continue;
        if ([v isKindOfClass:UIControl.class] || [v isKindOfClass:UILabel.class] ||
            [v isKindOfClass:UIImageView.class] || v.gestureRecognizers.count || v.isAccessibilityElement) return NO;
        if (depth>=4 || !freeSlot(v,button,[host convertRect:rect toView:v],depth+1)) return NO;
    }
    return YES;
}
void PVXPlaceQuickButton(UIViewController *vc, UIButton *button) {
    UIView *root = vc.viewIfLoaded;
    if (!root || !button) return;
    UIScrollView *list = mainList(root,root.bounds.size,0);
    UIView *header = [list isKindOfClass:UITableView.class] ? ((UITableView *)list).tableHeaderView : nil;
    UIView *bar = searchHost(root,root.bounds.size.width,0);
    if (PVXSearchIsEditing(vc) || nativeInput(bar,0)) bar = nil;
    for (int location=0;location<2;location++) {
        UIView *host = location == 0 ? header : bar;
        if (!host || host.hidden || !host.userInteractionEnabled || [host isKindOfClass:UIStackView.class] ||
            [host isKindOfClass:UINavigationBar.class] || host.bounds.size.width < 260) continue;
        BOOL top = host == header;
        if (top && host.bounds.size.height < 105) continue;
        CGFloat y = top ? 18 : host.bounds.size.height-MIN(24,host.bounds.size.height*.5)-17;
        for (NSInteger i=0;i<3;i++) {
            CGFloat x = top ? host.bounds.size.width-57 : host.bounds.size.width-89;
            if (top) { if (i == 1) x = 23; if (i == 2) y += 45; }
            else x -= 8*i;
            CGRect f = CGRectMake(x,y,34,34);
            if (!freeSlot(host,button,CGRectInset(f,-3,-2),0)) continue;
            if (button.superview!=host) [host addSubview:button];
            if (!CGRectEqualToRect(button.frame,f)) button.frame = f;
            if (host.subviews.lastObject != button) [host bringSubviewToFront:button];
            return;
        }
    }
    // The existing menu gestures still work when there is no free slot.
    [button removeFromSuperview];
}

static char pvCellClearedKey, pvCellStampKey, pvCellSizeKey;
static UIViewController *pvOwningVC(UIView *v) {
    UIResponder *r = v.nextResponder;
    for (int i = 0; r && i < 16; i++, r = r.nextResponder) {
        if ([r isKindOfClass:UIViewController.class]) return (UIViewController *)r;
    }
    return nil;
}
static BOOL pvBlockedVC(UIViewController *vc) {
    if (!vc) return NO;
    NSString *cls = NSStringFromClass(vc.class);
    if ([cls hasPrefix:@"PV"] || [vc isKindOfClass:UIAlertController.class] ||
        [vc isKindOfClass:UIActivityViewController.class] || [vc isKindOfClass:UIImagePickerController.class] ||
        [vc isKindOfClass:UIDocumentPickerViewController.class]) return YES;
    NSString *low = cls.lowercaseString;
    if ([low containsString:@"photo"] || [low containsString:@"media"] || [low containsString:@"viewer"] ||
        [low containsString:@"camera"] || [low containsString:@"gallery"] || [low containsString:@"picker"] ||
        [low containsString:@"sheet"] || [low containsString:@"popup"] || [low containsString:@"popover"] ||
        [low containsString:@"alert"] || [low containsString:@"menu"] || [low containsString:@"reaction"] ||
        [low containsString:@"sticker"] || [low containsString:@"emoji"]) return YES;
    if (vc.presentingViewController) {
        UIModalPresentationStyle st = vc.modalPresentationStyle;
        if (st == UIModalPresentationPopover || st == UIModalPresentationFormSheet ||
            st == UIModalPresentationPageSheet || st == UIModalPresentationOverCurrentContext) return YES;
        if (vc.isViewLoaded && vc.view.bounds.size.height > 10 &&
            vc.view.bounds.size.height < UIScreen.mainScreen.bounds.size.height * 0.85) return YES;
    }
    return NO;
}
static BOOL pvCellWallActive(UIView *cell) {
    if (!cell || !cell.window) return NO;
    BOOL appWall = [prefs() boolForKey:@"pvx.appwall"];
    BOOL chatWall = [prefs() boolForKey:@"pvx.wall"];
    if (!appWall && !chatWall) return NO;
    UIViewController *vc = pvOwningVC(cell);
    if (!vc) return NO;
    if (pvBlockedVC(vc)) return NO;
    if ([chats containsObject:vc]) return chatWall || appWall;
    return appWall;
}
static void pvStripCellSub(UIView *v, CGSize size, int depth) {
    if (!v || depth > 6 || v.hidden || [v isKindOfClass:PVPane.class] || [v isKindOfClass:UILabel.class] ||
        [v isKindOfClass:UIVisualEffectView.class] || [v isKindOfClass:UITextView.class] || [v isKindOfClass:UITextField.class]) return;
    if ([v isKindOfClass:UIControl.class] && v.bounds.size.width < size.width*.65) return;
    if (v.bounds.size.height <= 2.5) return;
    if ([v isKindOfClass:UIImageView.class]) {
        UIImageView *iv = (UIImageView *)v;
        if (iv.bounds.size.width >= size.width*.65 && iv.bounds.size.height >= size.height*.65) {
            BOOL stretch = iv.image && (!UIEdgeInsetsEqualToEdgeInsets(iv.image.capInsets, UIEdgeInsetsZero) ||
                                        (iv.image.size.width <= 44.0 && iv.image.size.height <= 44.0));
            if (stretch) iv.image = nil;
            iv.backgroundColor = UIColor.clearColor;
            iv.layer.backgroundColor = nil;
            iv.opaque = NO;
        }
        return;
    }
    if ((v.bounds.size.width >= size.width*.45 && v.bounds.size.height >= size.height*.45) ||
        (v.bounds.size.width >= 120.0 && v.bounds.size.height >= 20.0 && neutralFor(v.backgroundColor, v.traitCollection))) {
        if (neutralFor(v.backgroundColor, v.traitCollection)) { v.backgroundColor = UIColor.clearColor; v.opaque = NO; }
        if (v.layer.backgroundColor && neutralFor([UIColor colorWithCGColor:v.layer.backgroundColor], v.traitCollection))
            v.layer.backgroundColor = nil;
        for (CALayer *sl in v.layer.sublayers) {
            if ([sl isKindOfClass:CATextLayer.class] || [sl.delegate isKindOfClass:UIView.class] || sl.hidden) continue;
            if (sl.backgroundColor && neutralFor([UIColor colorWithCGColor:sl.backgroundColor], v.traitCollection))
                sl.backgroundColor = nil;
            if ([sl isKindOfClass:CAShapeLayer.class]) {
                CAShapeLayer *sh = (CAShapeLayer *)sl;
                if (sh.fillColor && neutralFor([UIColor colorWithCGColor:sh.fillColor], v.traitCollection))
                    sh.fillColor = nil;
            }
        }
    }
    for (UIView *sub in v.subviews) pvStripCellSub(sub, size, depth + 1);
}
static BOOL pvIsInsideCell(UIView *v) {
    UIView *cur = v.superview;
    for (int i = 0; cur && i < 6; i++, cur = cur.superview) {
        if ([cur isKindOfClass:UITableViewCell.class] || [cur isKindOfClass:UICollectionViewCell.class] ||
            [cur isKindOfClass:UITableViewHeaderFooterView.class] || [cur isKindOfClass:UICollectionReusableView.class]) return YES;
    }
    return NO;
}
UIColor *PVXFilterViewBgColor(UIView *v, UIColor *color) {
    static BOOL inFilter;
    if (inFilter || !v || !color || !NSThread.isMainThread) return color;
    if ([v isKindOfClass:PVPane.class] || [v isKindOfClass:UIControl.class] ||
        [v isKindOfClass:UIImageView.class] || [v isKindOfClass:UILabel.class] ||
        [v isKindOfClass:UIVisualEffectView.class] || [v isKindOfClass:UITabBar.class] ||
        [v isKindOfClass:UINavigationBar.class]) return color;
    NSString *vCls = NSStringFromClass(v.class);
    if ([vCls hasPrefix:@"PV"]) return color;
    BOOL appWall = [prefs() boolForKey:@"pvx.appwall"];
    BOOL chatWall = [prefs() boolForKey:@"pvx.wall"];
    if (!appWall && !chatWall) return color;
    // Allow pre-window clearing only for Zalo's own cell subclasses (never UIKit/PV cells).
    if (!v.window) {
        BOOL isZaloCell = ([v isKindOfClass:UITableViewCell.class] || [v isKindOfClass:UICollectionViewCell.class]) &&
                          ![vCls hasPrefix:@"UI"] && ![vCls hasPrefix:@"_UI"];
        if (!isZaloCell || !appWall || !neutralFor(color, v.traitCollection)) return color;
        v.opaque = NO;
        return UIColor.clearColor;
    }
    inFilter = YES;
    UIColor *out = color;
    if (neutralFor(color, v.traitCollection)) {
        BOOL listOrCell = [v isKindOfClass:UITableView.class] || [v isKindOfClass:UICollectionView.class] ||
                          [v isKindOfClass:UITableViewCell.class] || [v isKindOfClass:UICollectionViewCell.class] ||
                          [v isKindOfClass:UITableViewHeaderFooterView.class] || [v isKindOfClass:UICollectionReusableView.class];
        BOOL nestedCell = !listOrCell && pvIsInsideCell(v) && (v.bounds.size.width == 0 || v.bounds.size.width >= 140.0);
        BOOL bigBox = !listOrCell && !nestedCell && v.bounds.size.width >= 260.0 && v.bounds.size.height >= 120.0;
        BOOL topHeader = !listOrCell && !nestedCell && !bigBox && v.frame.origin.y <= 140.0 &&
                         v.bounds.size.width >= 280.0 && v.bounds.size.height >= 40.0 && v.bounds.size.height <= 140.0;
        if (listOrCell || nestedCell || bigBox || topHeader) {
            UIViewController *vc = pvOwningVC(v);
            BOOL okVC = vc && !pvBlockedVC(vc) && ([chats containsObject:vc] ? (chatWall || appWall) : appWall);
            if (topHeader && (!vc || !tabPage(vc))) okVC = NO;
            if (okVC) {
                NSString *low = vCls.lowercaseString;
                if (![low containsString:@"popup"] && ![low containsString:@"popover"] &&
                    ![low containsString:@"sheet"] && ![low containsString:@"menu"] &&
                    ![low containsString:@"alert"] && ![low containsString:@"toast"] &&
                    ![low containsString:@"record"] && ![low containsString:@"voice"] &&
                    ![low containsString:@"wave"]) {
                    v.opaque = NO;
                    out = UIColor.clearColor;
                }
            }
        }
    }
    inFilter = NO;
    return out;
}
BOOL PVXShouldKeepCellClear(UIView *cell, UIColor *color) {
    if (!objc_getAssociatedObject(cell, &pvCellClearedKey)) return NO;
    return pvCellWallActive(cell) && neutralFor(color, cell.traitCollection);
}
void PVXMakeCellTransparent(UIView *cell) {
#if !TARGET_OS_SIMULATOR
    if (cell.window && ([cell isKindOfClass:UITableViewCell.class] || [cell isKindOfClass:UICollectionViewCell.class])) {
        static NSMutableSet<NSString *> *loggedClasses;
        static dispatch_once_t onceLog;
        dispatch_once(&onceLog, ^{ loggedClasses = [NSMutableSet set]; });
        NSString *cellCls = NSStringFromClass(cell.class);
        if (![loggedClasses containsObject:cellCls] && loggedClasses.count < 12) {
            UIViewController *vc = pvOwningVC(cell);
            NSString *vcName = vc ? NSStringFromClass(vc.class) : @"-";
            if (![vcName hasPrefix:@"PV"]) {
                [loggedClasses addObject:cellCls];
                UIView *cv = [cell respondsToSelector:@selector(contentView)] ? [(id)cell contentView] : nil;
                UIView *bv = [cell respondsToSelector:@selector(backgroundView)] ? [(id)cell backgroundView] : nil;
                NSMutableString *subDesc = [NSMutableString string];
                NSUInteger n = 0;
                for (UIView *sub in (cv ? cv.subviews : cell.subviews)) {
                    if (n++ >= 3) break;
                    [subDesc appendFormat:@"%@(%dx%d,bg=%d,c=%d) ",
                     NSStringFromClass(sub.class), (int)sub.bounds.size.width, (int)sub.bounds.size.height,
                     sub.backgroundColor != nil && ![sub.backgroundColor isEqual:UIColor.clearColor],
                     sub.layer.contents != nil];
                }
                PVLog(@"ui: cell=%@ vc=%@ active=%d tab=%d bg=%d lbg=%d c=%d cbg=%d cc=%d bgv=%@ subs=[%@]",
                      cellCls, vcName, pvCellWallActive(cell), vc ? tabPage(vc) : 0,
                      cell.backgroundColor != nil && ![cell.backgroundColor isEqual:UIColor.clearColor],
                      cell.layer.backgroundColor != NULL, cell.layer.contents != nil,
                      cv.backgroundColor != nil && ![cv.backgroundColor isEqual:UIColor.clearColor],
                      cv.layer.contents != nil, bv ? NSStringFromClass(bv.class) : @"-", subDesc);
            }
        }
    }
#endif
    if (!pvCellWallActive(cell)) return;
    UIView *content = [cell respondsToSelector:@selector(contentView)] ? [(id)cell contentView] : nil;
    UIView *existingBg = [cell respondsToSelector:@selector(backgroundView)] ? [(id)cell backgroundView] : nil;
    CFTimeInterval now = CACurrentMediaTime();
    NSNumber *stamp = objc_getAssociatedObject(cell, &pvCellStampKey);
    NSValue *prevSize = objc_getAssociatedObject(cell, &pvCellSizeKey);
    BOOL contentClear = !content || !content.backgroundColor || [content.backgroundColor isEqual:UIColor.clearColor];
    if (stamp && prevSize && now - stamp.doubleValue < 0.25 &&
        CGSizeEqualToSize(prevSize.CGSizeValue, cell.bounds.size) &&
        [cell.backgroundColor isEqual:UIColor.clearColor] && contentClear && !existingBg) return;
    objc_setAssociatedObject(cell, &pvCellStampKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, &pvCellSizeKey, [NSValue valueWithCGSize:cell.bounds.size], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(cell, &pvCellClearedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (neutralFor(cell.backgroundColor, cell.traitCollection)) cell.backgroundColor = UIColor.clearColor;
    if (cell.layer.backgroundColor && neutralFor([UIColor colorWithCGColor:cell.layer.backgroundColor], cell.traitCollection))
        cell.layer.backgroundColor = nil;
    cell.opaque = NO;
    if (existingBg && ![existingBg isKindOfClass:UIImageView.class] && ![existingBg isKindOfClass:UIVisualEffectView.class]) {
        if (neutralFor(existingBg.backgroundColor, existingBg.traitCollection)) {
            existingBg.backgroundColor = UIColor.clearColor;
            existingBg.opaque = NO;
        }
        if (existingBg.layer.backgroundColor && neutralFor([UIColor colorWithCGColor:existingBg.layer.backgroundColor], existingBg.traitCollection))
            existingBg.layer.backgroundColor = nil;
        pvStripCellSub(existingBg, cell.bounds.size, 0);
        if (!existingBg.subviews.count) [(id)cell setBackgroundView:nil];
    }
    if ([cell respondsToSelector:@selector(backgroundConfiguration)]) {
        UIBackgroundConfiguration *cfg = [(id)cell backgroundConfiguration];
        if (cfg && !cfg.customView && !cfg.image && !cfg.visualEffect &&
            (!cfg.backgroundColor || neutralFor(cfg.backgroundColor, cell.traitCollection))) {
            UIBackgroundConfiguration *copy = [cfg copy];
            copy.backgroundColor = UIColor.clearColor;
            [(id)cell setBackgroundConfiguration:copy];
        }
    }
    if (content) {
        if (neutralFor(content.backgroundColor, content.traitCollection)) content.backgroundColor = UIColor.clearColor;
        if (content.layer.backgroundColor && neutralFor([UIColor colorWithCGColor:content.layer.backgroundColor], content.traitCollection))
            content.layer.backgroundColor = nil;
        content.opaque = NO;
        pvStripCellSub(content, cell.bounds.size, 0);
    }
    for (UIView *sub in cell.subviews) {
        if (sub == content || sub.hidden || [sub isKindOfClass:PVPane.class]) continue;
        if ([NSStringFromClass(sub.class) containsString:@"Background"] &&
            sub.bounds.size.width >= cell.bounds.size.width*.5 &&
            (!sub.backgroundColor || neutralFor(sub.backgroundColor, sub.traitCollection))) {
            sub.hidden = YES;
        }
    }
}

void PVXRefreshSurfaces(void) {
    appImage = chatImage = nil;
    [UIView performWithoutAnimation:^{
        for (UIViewController *vc in tabs.allObjects) {
            PVSurfaceState *s = objc_getAssociatedObject(vc,&rootKey);
            [s reset];
            objc_setAssociatedObject(vc,&rootKey,nil,OBJC_ASSOCIATION_ASSIGN);
            if (vc.isViewLoaded) { PVXApplyAppWallpaper(vc); [vc.view setNeedsLayout]; }
        }
        for (UIViewController *vc in chats.allObjects) {
            PVSurfaceState *s = objc_getAssociatedObject(vc,&chatKey);
            [s reset];
            objc_setAssociatedObject(vc,&chatKey,nil,OBJC_ASSOCIATION_ASSIGN);
            if (vc.isViewLoaded) PVXApplyChatWallpaper(vc);
        }
    }];
}
