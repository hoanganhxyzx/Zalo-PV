// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVExtras.h"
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
NSURL *PVXAppWallURL(void) {
    return [PVXWallURL().URLByDeletingLastPathComponent URLByAppendingPathComponent:@"app-wallpaper.jpg"];
}
static BOOL isList(UIView *v) {
    return [v isKindOfClass:UITableView.class] || [v isKindOfClass:UICollectionView.class];
}
// Support every tab and its pushed pages. Standalone navigation stacks
// may host the app's own settings, but leave system, web and media UI alone.
static BOOL screenEligible(UIViewController *vc) {
    if (!vc || [vc isKindOfClass:UINavigationController.class] || [vc isKindOfClass:UITabBarController.class] ||
        [vc isKindOfClass:UIAlertController.class] || [vc isKindOfClass:UIActivityViewController.class] ||
        [vc isKindOfClass:UIImagePickerController.class] || [vc isKindOfClass:UIDocumentPickerViewController.class] ||
        [vc isKindOfClass:UIPageViewController.class] || [vc isKindOfClass:UISplitViewController.class]) return NO;
    UINavigationController *nav = vc.navigationController;
    if ([nav isKindOfClass:UIImagePickerController.class]) return NO;
    BOOL page = nav && vc.parentViewController == nav && [nav.viewControllers containsObject:vc];
    BOOL tab = vc.tabBarController && vc.parentViewController == vc.tabBarController;
    if (!page && !tab) return NO;
    NSString *path = [NSBundle bundleForClass:vc.class].bundlePath;
    if ([path hasPrefix:@"/System/"] && vc.class != UIViewController.class && vc.class != UITableViewController.class) return NO;
    return YES;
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
@interface PVPane : UIVisualEffectView
- (void)sample:(UIImage *)image inWall:(UIImageView *)wall;
@end
@implementation PVPane {
    CALayer *_refraction;
    CAGradientLayer *_glint;
}
- (instancetype)init {
    UIVisualEffect *effect = nil;
    Class glass = NSClassFromString(@"UIGlassEffect");
    if (!UIAccessibilityIsReduceTransparencyEnabled() && [glass respondsToSelector:@selector(effectWithStyle:)])
        effect = ((id (*)(id, SEL, NSInteger))objc_msgSend)(glass,@selector(effectWithStyle:),1);
    if (!effect) effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial];
    if ((self = [super initWithEffect:effect])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.clipsToBounds = YES;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = .8;
        // Clear native glass refracts the wallpaper. Keep text legible even on
        // saturated photos, with the wash confined to this background panel.
        self.contentView.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits){
            return traits.userInterfaceStyle == UIUserInterfaceStyleDark ?
                [UIColor colorWithWhite:.075 alpha:.47] : [UIColor colorWithWhite:1 alpha:.61];
        }];
        _refraction = [CALayer layer];
        _refraction.magnificationFilter = kCAFilterLinear;
        _glint = [CAGradientLayer layer];
        _glint.startPoint = CGPointMake(.1,0);
        _glint.endPoint = CGPointMake(.2,1);
        _glint.locations = @[@0,@.24,@.86,@1];
        [self.contentView.layer addSublayer:_refraction];
        [self.contentView.layer addSublayer:_glint];
        [self rim];
    }
    return self;
}
- (void)rim {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:dark ? .27 : .78].CGColor;
    _refraction.opacity = dark ? .38 : .28;
    _glint.colors = @[(id)[UIColor colorWithWhite:1 alpha:dark ? .14 : .32].CGColor,
                      (id)[UIColor colorWithWhite:1 alpha:dark ? .045 : .09].CGColor,
                      (id)[UIColor colorWithWhite:1 alpha:.015].CGColor,
                      (id)[UIColor colorWithWhite:1 alpha:dark ? .07 : .23].CGColor];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _refraction.frame = _glint.frame = self.contentView.bounds;
    [CATransaction commit];
}
- (void)sample:(UIImage *)image inWall:(UIImageView *)wall {
    if (!image || !wall || CGRectIsEmpty(wall.bounds) || CGRectIsEmpty(self.bounds) || UIAccessibilityIsReduceTransparencyEnabled()) {
        if (_refraction.contents) _refraction.contents = nil;
        return;
    }
    CGSize size = wall.image.size;
    if (size.width < 1 || size.height < 1) return;
    CGFloat zoom = MAX(wall.bounds.size.width/size.width,wall.bounds.size.height/size.height);
    CGRect r = [self convertRect:self.bounds toView:wall];
    if (CGRectIsNull(r) || !CGRectIntersectsRect(wall.bounds,r)) return;
    // Match aspect-fill geometry, with a slight magnification at the rim.
    CGFloat x = .5+(CGRectGetMidX(r)-CGRectGetMidX(wall.bounds))/(size.width*zoom);
    CGFloat y = .5+(CGRectGetMidY(r)-CGRectGetMidY(wall.bounds))/(size.height*zoom);
    CGFloat w = .96*r.size.width/(size.width*zoom), h = .93*r.size.height/(size.height*zoom);
    CGRect crop = CGRectMake(MAX(0,MIN(1-w,x-w*.5)),MAX(0,MIN(1-h,y-h*.5)),w,h);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    if (_refraction.contents != (__bridge id)image.CGImage) _refraction.contents = (__bridge id)image.CGImage;
    if (!CGRectEqualToRect(_refraction.contentsRect,crop)) _refraction.contentsRect = crop;
    [CATransaction commit];
}
- (void)traitCollectionDidChange:(UITraitCollection *)prev { [super traitCollectionDidChange:prev]; [self rim]; }
@end

static void place(PVPane *panel, UIView *host, CGRect frame, CGFloat radius) {
    if (panel.superview != host) [host insertSubview:panel atIndex:0];
    else if (![host.subviews.firstObject isKindOfClass:PVPane.class]) [host sendSubviewToBack:panel];
    if (!CGRectEqualToRect(panel.frame,frame)) panel.frame = frame;
    if (panel.layer.cornerRadius != radius) panel.layer.cornerRadius = radius;
}

static UIImageView *backdrop(UIImage *image, BOOL soften) {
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
@property(nonatomic) CGFloat addedBottom, appliedBottom;
- (void)fitTabBar;
- (void)detachList;
@property(nonatomic,strong) UIImageView *wall;
@property(nonatomic,strong) UIImage *sample;
@property(nonatomic,strong) UIView *previous;
@property(nonatomic,strong) PVPane *search,*tools;
@property(nonatomic,strong) NSMapTable<UIView *,UIColor *> *colors, *layerColors;
@property(nonatomic,strong) NSMapTable<UIView *,UIBackgroundConfiguration *> *configs;
@property(nonatomic,strong) NSHashTable<PVPane *> *rows;
@property(nonatomic) BOOL glassEnabled, updating;
@end
static BOOL neutral(UIColor *color) {
    CGFloat r=0,g=0,b=0,a=0;
    return [color getRed:&r green:&g blue:&b alpha:&a] && a>.45 && MAX(r,MAX(g,b))-MIN(r,MIN(g,b))<.075;
}
@implementation PVSurfaceState
- (instancetype)init {
    if ((self = [super init])) {
        _colors = NSMapTable.weakToStrongObjectsMapTable;
        _layerColors = NSMapTable.weakToStrongObjectsMapTable;
        _configs = NSMapTable.weakToStrongObjectsMapTable;
        _rows = NSHashTable.weakObjectsHashTable;
    }
    return self;
}
- (void)clearPanel:(UIView *)view {
    if (!view || [view isKindOfClass:UIControl.class] || [view isKindOfClass:UIImageView.class] ||
        [view isKindOfClass:UILabel.class] || [view isKindOfClass:UIVisualEffectView.class]) return;
    UIColor *color = view.backgroundColor;
    if (neutral(color)) {
        [_colors setObject:color forKey:view];
        view.backgroundColor = UIColor.clearColor;
    }
    CGColorRef backing = view.layer.backgroundColor;
    if (backing && CGColorGetAlpha(backing) > .45) {
        UIColor *fill = [UIColor colorWithCGColor:backing];
        if (neutral(fill)) {
            [_layerColors setObject:fill forKey:view];
            view.layer.backgroundColor = nil;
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
    if (fabs(inset.bottom-_appliedBottom) > .5) _addedBottom = 0;
    CGFloat missing = MAX(0,overlap - (list.adjustedContentInset.bottom-_addedBottom));
    if (fabs(missing-_addedBottom) > .5) {
        inset.bottom += missing-_addedBottom;
        _addedBottom = missing;
        _appliedBottom = inset.bottom;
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
        inset.bottom -= _addedBottom;
        _list.contentInset = inset;
    }
    _addedBottom = 0;
    if (_list && objc_getAssociatedObject(_list,&listKey) == self) objc_setAssociatedObject(_list,&listKey,nil,OBJC_ASSOCIATION_ASSIGN);
}
- (void)reset {
    _updating = YES;
    [self detachList];
    if (_wall && isList(_root) && [(id)_root backgroundView] == _wall) [(id)_root setBackgroundView:_previous];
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
}
@end

void PVXApplyChatWallpaper(UIViewController *chat) {
    if (!chat.isViewLoaded) return;
    if (!chats) chats = NSHashTable.weakObjectsHashTable;
    [chats addObject:chat];
    BOOL own = [prefs() boolForKey:@"pvx.wall"];
    if (!own && ![prefs() boolForKey:@"pvx.appwall"]) return;
    if (own && !chatImage) chatImage = [UIImage imageWithContentsOfFile:PVXWallURL().path];
    if (!own && !appImage) appImage = [UIImage imageWithContentsOfFile:PVXAppWallURL().path];
    UIImage *picture = own ? chatImage : appImage;
    if (!picture) return;
    UITableView *table = [chat isKindOfClass:UITableViewController.class] ? ((UITableViewController *)chat).tableView : nil;
    if (!table && [chat respondsToSelector:@selector(tableView)]) {
        id candidate = [(UITableViewController *)chat tableView];
        if ([candidate isKindOfClass:UITableView.class]) table = candidate;
    }
    if (!table) for (UIView *v in chat.view.subviews) if ([v isKindOfClass:UITableView.class]) { table = (id)v; break; }
    if (!table) return;
    PVSurfaceState *old = objc_getAssociatedObject(chat,&chatKey);
    if (old && old.root == table && table.backgroundView == old.wall) return;
    [old reset];
    PVSurfaceState *state = [PVSurfaceState new];
    state.root = table; state.previous = table.backgroundView;
    state.wall = backdrop(picture,[prefs() boolForKey:own ? @"pvx.walldim" : @"pvx.appwalldim"]);
    objc_setAssociatedObject(chat,&chatKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [state clearPanel:table];
    table.backgroundView = state.wall;
}

// Only the large, vertical, primary list. Never walk into an avatar carousel,
// a search result overlay or the contents of a row to clear its background.
static UIScrollView *mainList(UIView *v, CGSize size, int depth) {
    if (v.hidden || depth > 6 || v.bounds.size.width < size.width*.78 || v.bounds.size.height < size.height*.38) return nil;
    if (isList(v)) return (id)v;
    if ([v isKindOfClass:UIControl.class] || [v isKindOfClass:UIImageView.class] ||
        [v isKindOfClass:UIVisualEffectView.class] || [v isKindOfClass:UILabel.class]) return nil;
    for (UIView *sub in v.subviews) {
        UIScrollView *found = mainList(sub,size,depth+1);
        if (found) return found;
    }
    if ([v isKindOfClass:UIScrollView.class] && ![v isKindOfClass:UITextView.class] &&
        ![(UIScrollView *)v isPagingEnabled] && ((UIScrollView *)v).contentSize.width <= size.width*1.1 &&
        ![NSStringFromClass(v.class) containsString:@"Web"]) return (id)v;
    return nil;
}

// Only neutral, full-width structural containers are cleared. Never walk
// through badges, artwork, avatar views, switches or a nested scrolling feed.
static void clearShells(PVSurfaceState *s, UIView *host, CGFloat width, int depth) {
    if (!host || width < 100 || depth > 5) return;
    for (UIView *v in host.subviews) {
        if (v.hidden || v.bounds.size.width < width*.66 || v.bounds.size.height < 24 ||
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
static void decorateHeader(PVSurfaceState *state, UIView *header) {
    if (!header || header.hidden || [header isKindOfClass:UIImageView.class] ||
        [header isKindOfClass:UILabel.class] || [header isKindOfClass:UIControl.class] ||
        [header isKindOfClass:UIScrollView.class] || [header isKindOfClass:UIVisualEffectView.class]) return;
    [state clearPanel:header];
    UIView *content = [header isKindOfClass:UITableViewHeaderFooterView.class] ?
        ((UITableViewHeaderFooterView *)header).contentView : header;
    [state clearPanel:content];
    clearShells(state,content,content.bounds.size.width,0);
    BOOL tall = content.bounds.size.height >= 85 && content.bounds.size.height < 400;
    if (tall && ![state.search isDescendantOfView:header]) tile(state,content,YES);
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
        if (!full || h < 24) { tile(state,content,NO); continue; }
        BOOL selected = [(id)cell isSelected] || [(id)cell isHighlighted];
        if (selected) { tile(state,content,NO); continue; }
        UIBackgroundConfiguration *config = [(id)cell backgroundConfiguration];
        if (config && !config.customView && !config.image && !config.visualEffect &&
            (!config.backgroundColor || neutral(config.backgroundColor))) {
            [state.configs setObject:config forKey:cell];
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
        clearShells(state,content,w,0);
        tile(state,content,h <= 360);
    }
}
void PVXWallList(UIScrollView *sv) {
    PVSurfaceState *state = objc_getAssociatedObject(sv,&listKey);
    if (!state || state.updating || state.list != sv || ![sv isDescendantOfView:state.root]) return;
    state.updating = YES;
    [state fitTabBar];
    [state clearPanel:sv];
    if ([sv isKindOfClass:UITableView.class]) {
        UITableView *table = (id)sv;
        decorateHeader(state,table.tableHeaderView);
        decorateHeader(state,table.tableFooterView);
    }
    if (isList(sv)) {
        UIView *background = [(id)sv backgroundView];
        if (background && background != state.wall) {
            [state clearPanel:background];
            clearShells(state,background,sv.bounds.size.width,0);
        }
        decorateRows(state,sv,0);
    } else {
        clearShells(state,sv,sv.bounds.size.width,0);
        for (UIView *section in sv.subviews) {
            if ([section isMemberOfClass:UIView.class] && section.bounds.size.width >= sv.bounds.size.width*.8 &&
                section.bounds.size.height >= 40 && section.bounds.size.height <= 300 && section.subviews.count)
                tile(state,section,YES);
        }
    }
    state.updating = NO;
}

// Locate a search strip by its visible title or a system search control.
static UIView *searchHost(UIView *v, CGFloat width, int depth) {
    if (!v || depth > 7 || v.hidden || [v isKindOfClass:PVPane.class] || [v isKindOfClass:UIImageView.class]) return nil;
    if ([v isKindOfClass:UIScrollView.class] && ![v isKindOfClass:UISearchBar.class]) return nil;
    BOOL found = [v isKindOfClass:UISearchBar.class] || [v isKindOfClass:UISearchTextField.class];
    NSString *label = [v isKindOfClass:UILabel.class] ? ((UILabel *)v).text :
        [v isKindOfClass:UITextField.class] ? ((UITextField *)v).placeholder :
        [v isKindOfClass:UIButton.class] ? ((UIButton *)v).currentTitle : nil;
    NSString *text = [label.lowercaseString stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (found || [text isEqual:@"tìm kiếm"] || [text isEqual:@"search"]) {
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

static void applySearch(UIViewController *vc, PVSurfaceState *state) {
    CGFloat w = vc.view.bounds.size.width;
    UIView *host = searchHost(vc.view,w,0);
    if (!host && vc.navigationController.topViewController == vc)
        host = searchHost(vc.navigationController.navigationBar,w,0);
    if (!host && [state.list isKindOfClass:UITableView.class])
        host = searchHost(((UITableView *)state.list).tableHeaderView,w,0);
    if (!host || host.bounds.size.width < 265) {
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
        if (child.hidden || [child isKindOfClass:PVPane.class] || child.bounds.size.width > 125) continue;
        if (CGRectGetMidX(child.frame) > width*.72 && child.bounds.size.height >= 16)
            tail = MAX(tail,width-CGRectGetMinX(child.frame)+5);
    }
    tail = tail ? MAX(51,MIN(124,tail)) : 0;
    place(state.search,host,CGRectMake(6,y,width-12-tail,height),height/2);
    if (tail) place(state.tools,host,CGRectMake(width-tail,y,tail-6,height),height/2);
    else [state.tools removeFromSuperview];
    [state.search sample:state.sample inWall:state.wall];
    if (tail) [state.tools sample:state.sample inWall:state.wall];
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
        UITabBar *bar = vc.tabBarController.tabBar;
        if (![bar.tintColor isEqual:accent]) bar.tintColor = accent;
        UINavigationBar *nav = vc.navigationController.navigationBar;
        if (nav && ![nav.tintColor isEqual:accent]) nav.tintColor = accent;
    }
    UIView *root = vc.view;
    UIScrollView *list = mainList(root,root.bounds.size,0);
    BOOL tab = vc.tabBarController && (vc.parentViewController == vc.tabBarController ||
        vc.navigationController.viewControllers.firstObject == vc);
    if (!tab && !list) return;
    if (!tabs) tabs = NSHashTable.weakObjectsHashTable;
    [tabs addObject:vc];
    BOOL glassEnabled = PVXListGlassActive(vc);
    if ([prefs() boolForKey:@"pvx.appwall"] && !appImage) appImage = [UIImage imageWithContentsOfFile:PVXAppWallURL().path];
    if (!glassEnabled && !appImage) return;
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
    if (appImage && !s.wall) {
        if (glassEnabled) s.sample = glassSample(appImage);
        s.wall = backdrop(appImage,[prefs() boolForKey:@"pvx.appwalldim"]);
        if (isList(root)) {
            s.previous = [(id)root backgroundView];
            [(id)root setBackgroundView:s.wall];
        } else [root insertSubview:s.wall atIndex:0];
    }
    if (s.wall && isList(root) && [(id)root backgroundView] != s.wall) {
        s.previous = [(id)root backgroundView];
        [(id)root setBackgroundView:s.wall];
    }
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
    if (list) for (UIView *v = list.superview; v && v != root && [v isDescendantOfView:root]; v = v.superview)
        if (v.bounds.size.width >= root.bounds.size.width*.8) [s clearPanel:v];
    if (s.wall && ![root isKindOfClass:UIScrollView.class]) clearShells(s,root,root.bounds.size.width,0);
    if (glassEnabled) applySearch(vc,s);
    s.updating = NO;
    if (list) PVXWallList(list);
}

BOOL PVXHasSearchGlass(UIViewController *vc) {
    PVSurfaceState *state = objc_getAssociatedObject(vc,&rootKey);
    return state.search.superview != nil;
}

// Put the personal settings shortcut in the profile header, or beside the
// native settings item. Never cover the last item of a scrolling list.
void PVXPlaceQuickButton(UIViewController *vc, UIButton *button) {
    UIView *root = vc.viewIfLoaded;
    if (!root || !button) return;
    UIScrollView *list = mainList(root,root.bounds.size,0);
    UIView *header = [list isKindOfClass:UITableView.class] ? ((UITableView *)list).tableHeaderView : nil;
    UIView *host = nil;
    CGRect frame = CGRectZero;
    if (header.bounds.size.height >= 110 && header.bounds.size.width >= 260 &&
        header.userInteractionEnabled && ![header isKindOfClass:UIStackView.class]) {
        host = header;
        frame = CGRectMake(header.bounds.size.width-57,18,34,34);
    } else {
        UIView *bar = searchHost(root,root.bounds.size.width,0);
        if (bar && bar.userInteractionEnabled && ![bar isKindOfClass:UINavigationBar.class]) {
            CGFloat edge = bar.bounds.size.width-52;
            for (UIView *v in bar.subviews) {
                if (v == button || v.hidden || [v isKindOfClass:PVPane.class]) continue;
                if (v.frame.origin.x > bar.bounds.size.width*.6 && v.bounds.size.width < 102)
                    edge = MIN(edge,CGRectGetMinX(v.frame));
            }
            host = bar;
            frame = CGRectMake(edge-40,bar.bounds.size.height-MIN(24,bar.bounds.size.height/2)-17,34,34);
        } else {
            host = root;
            frame = CGRectMake(CGRectGetMaxX(root.bounds)-root.safeAreaInsets.right-95,
                               CGRectGetMinY(root.bounds)+root.safeAreaInsets.top+6,34,34);
        }
    }
    if (button.superview != host) [host addSubview:button];
    if (!CGRectEqualToRect(button.frame,frame)) button.frame = frame;
    if (host.subviews.lastObject != button) [host bringSubviewToFront:button];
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
