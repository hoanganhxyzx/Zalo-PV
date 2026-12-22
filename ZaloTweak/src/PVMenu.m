// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVMenu.h"
#import "PVTile.h"

static UIColor *PVRGBHex(unsigned rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 255) / 255.0 green:((rgb >> 8) & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}
static UIColor *PVToneTop(PVTone tone) {
    static const unsigned top[] = { 0xFF8733, 0x4C9BFF, 0x43C96B, 0x9C7BFF, 0xFF6FA5, 0x2FBFD0, 0x8E95A1, 0xFF5C54 };
    return PVRGBHex(top[tone]);
}
UIImage *PVToneTile(NSString *symbol, PVTone tone) {
    static const unsigned low[] = { 0xF2590A, 0x1F6FEB, 0x1F9E48, 0x7147E8, 0xE0397A, 0x0F8FA3, 0x666D79, 0xD92424 };
    // A symbol this iOS does not have yet still gets a tile.
    return PVTileColored(symbol, PVToneTop(tone), PVRGBHex(low[tone])) ?: PVTileColored(@"circle.fill", PVToneTop(tone), PVRGBHex(low[tone]));
}

@implementation PVMenuItem
+ (instancetype)row:(NSString *)title symbol:(NSString *)symbol tone:(PVTone)tone value:(NSString *)value tap:(void (^)(UIView *))tap {
    PVMenuItem *i = [self new];
    i.title = title; i.symbol = symbol; i.tone = tone; i.value = value; i.tap = tap; i.leaves = tap != nil;
    return i;
}
+ (instancetype)toggle:(NSString *)title symbol:(NSString *)symbol tone:(PVTone)tone detail:(NSString *)detail isOn:(BOOL (^)(void))isOn flip:(void (^)(BOOL))flip {
    PVMenuItem *i = [self new];
    i.title = title; i.symbol = symbol; i.tone = tone; i.detail = detail; i.isOn = isOn; i.flip = flip;
    return i;
}
@end

@implementation PVMenuSection
+ (instancetype)title:(NSString *)title style:(PVMenuStyle)style items:(NSArray<PVMenuItem *> *)items footer:(NSString *)footer {
    PVMenuSection *s = [self new];
    s.title = title; s.style = style; s.items = items; s.footer = footer;
    return s;
}
@end

#pragma mark - One tile of a board

@interface PVMenuTile : UIControl
@end
@implementation PVMenuTile {
    PVMenuItem *_item;
    UIImageView *_icon;
    UILabel *_name, *_state;
    BOOL _shortcut;
}
- (instancetype)initWithItem:(PVMenuItem *)item shortcut:(BOOL)shortcut {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _item = item; _shortcut = shortcut;
    self.layer.cornerRadius = 16;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    _icon = [UIImageView new];
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    _name = [UILabel new];
    _name.text = item.title;
    _name.numberOfLines = 2;
    _name.font = [UIFont systemFontOfSize:shortcut ? 15 : 16 weight:UIFontWeightSemibold];
    _name.adjustsFontSizeToFitWidth = YES; _name.minimumScaleFactor = .85;
    _state = [UILabel new];
    _state.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    _state.textColor = UIColor.secondaryLabelColor;
    UIStackView *words = [[UIStackView alloc] initWithArrangedSubviews:@[ _name, _state ]];
    words.axis = UILayoutConstraintAxisVertical;
    words.spacing = 1;
    UIStackView *all = [[UIStackView alloc] initWithArrangedSubviews:@[ _icon, words ]];
    all.translatesAutoresizingMaskIntoConstraints = NO;
    all.userInteractionEnabled = NO;
    all.alignment = UIStackViewAlignmentCenter;
    CGFloat side = shortcut ? 40 : 34;
    if (shortcut) {
        all.axis = UILayoutConstraintAxisVertical; all.spacing = 7;
        _name.textAlignment = _state.textAlignment = NSTextAlignmentCenter;
        words.alignment = UIStackViewAlignmentCenter;
    } else all.spacing = 10;
    [self addSubview:all];
    [NSLayoutConstraint activateConstraints:@[
        [_icon.widthAnchor constraintEqualToConstant:side], [_icon.heightAnchor constraintEqualToConstant:side],
        [all.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:shortcut ? 4 : 11],
        [all.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:shortcut ? -4 : -8],
        [all.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [self.heightAnchor constraintGreaterThanOrEqualToConstant:shortcut ? 98 : 68],
        [all.topAnchor constraintGreaterThanOrEqualToAnchor:self.topAnchor constant:8],
        [all.bottomAnchor constraintLessThanOrEqualToAnchor:self.bottomAnchor constant:-8],
    ]];
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = item.title;
    [self addTarget:self action:@selector(pressed) forControlEvents:UIControlEventTouchUpInside];
    [self show];
    return self;
}
- (void)show {
    BOOL on = _item.isOn && _item.isOn();
    if (_item.isOn) {
        _icon.image = PVToneTile(_item.symbol, on ? _item.tone : PVToneGray);
        _state.text = on ? @"Đang bật" : @"Tắt";
        _state.textColor = on ? PVToneTop(_item.tone) : UIColor.secondaryLabelColor;
        self.accessibilityTraits = UIAccessibilityTraitButton | (on ? UIAccessibilityTraitSelected : 0);
        self.accessibilityValue = _state.text;
    } else {
        _icon.image = PVToneTile(_item.symbol, _item.tone);
        _state.text = _item.value;
        _state.hidden = !_item.value.length;
        self.accessibilityTraits = UIAccessibilityTraitButton;
        self.accessibilityValue = _item.value;
    }
    self.backgroundColor = on ? [PVToneTop(_item.tone) colorWithAlphaComponent:.2] : UIColor.tertiarySystemFillColor;
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:highlighted ? .08 : .25 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.transform = highlighted ? CGAffineTransformMakeScale(.96, .96) : CGAffineTransformIdentity;
        self.alpha = highlighted ? .75 : 1;
    } completion:nil];
}
- (void)pressed {
    if (!_item.isOn) { if (_item.tap) _item.tap(self); return; }
    [[UIImpactFeedbackGenerator new] impactOccurred];
    if (_item.flip) _item.flip(!_item.isOn());
    [self show];
}
@end

#pragma mark - Cells

@interface PVMenuBoardCell : UITableViewCell
@end
@implementation PVMenuBoardCell
- (void)fill:(PVMenuSection *)section {
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    BOOL shortcut = section.style == PVMenuShortcuts;
    NSUInteger across = shortcut ? 3 : 2;
    // Very large text needs the room.
    if (UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory)) across--;
    UIStackView *lines = [UIStackView new];
    lines.axis = UILayoutConstraintAxisVertical;
    lines.spacing = 9;
    lines.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSUInteger i = 0; i < section.items.count; i += across) {
        UIStackView *line = [UIStackView new];
        line.distribution = UIStackViewDistributionFillEqually;
        line.spacing = 9;
        for (NSUInteger k = i; k < i + across; k++)
            [line addArrangedSubview:k < section.items.count ? [[PVMenuTile alloc] initWithItem:section.items[k] shortcut:shortcut] : [UIView new]];
        [lines addArrangedSubview:line];
    }
    [self.contentView addSubview:lines];
    NSLayoutConstraint *end = [lines.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-11];
    end.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [lines.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:11], end,
        [lines.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:11],
        [lines.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-11],
    ]];
}
@end

@interface PVMenuRowCell : UITableViewCell
@end
@implementation PVMenuRowCell
- (void)fill:(PVMenuItem *)item {
    UIImageView *icon = [[UIImageView alloc] initWithImage:item.picture ?: PVToneTile(item.symbol, item.tone)];
    icon.contentMode = item.picture ? UIViewContentModeScaleAspectFill : UIViewContentModeScaleAspectFit;
    if (item.picture) { icon.layer.cornerRadius = 9; icon.clipsToBounds = YES; }
    UILabel *title = [UILabel new], *detail = [UILabel new], *value = [UILabel new];
    title.text = item.title; title.numberOfLines = 0;
    title.font = [UIFont systemFontOfSize:18 weight:UIFontWeightMedium];
    detail.text = item.detail; detail.numberOfLines = 0; detail.hidden = !item.detail.length;
    detail.font = [UIFont systemFontOfSize:15]; detail.textColor = UIColor.secondaryLabelColor;
    value.text = item.value; value.hidden = !item.value.length;
    value.font = [UIFont systemFontOfSize:16]; value.textColor = UIColor.secondaryLabelColor;
    value.textAlignment = NSTextAlignmentRight;
    UIStackView *words = [[UIStackView alloc] initWithArrangedSubviews:@[ title, detail ]];
    words.axis = UILayoutConstraintAxisVertical; words.spacing = 2;
    UIStackView *all = [[UIStackView alloc] initWithArrangedSubviews:@[ icon, words, value ]];
    all.spacing = 13; all.alignment = UIStackViewAlignmentCenter;
    all.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentView addSubview:all];
    [words setContentHuggingPriority:200 forAxis:UILayoutConstraintAxisHorizontal];
    [title setContentCompressionResistancePriority:760 forAxis:UILayoutConstraintAxisHorizontal];
    [value setContentCompressionResistancePriority:740 forAxis:UILayoutConstraintAxisHorizontal];
    [value setContentHuggingPriority:800 forAxis:UILayoutConstraintAxisHorizontal];
    [NSLayoutConstraint activateConstraints:@[
        [icon.widthAnchor constraintEqualToConstant:32], [icon.heightAnchor constraintEqualToConstant:32],
        [all.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:16],
        [all.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:item.leaves ? -4 : -14],
        [all.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:12],
        [all.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-12],
        [all.heightAnchor constraintGreaterThanOrEqualToConstant:32],
    ]];
    self.separatorInset = UIEdgeInsetsMake(0, 61, 0, 0);
    self.accessoryType = item.leaves ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    self.isAccessibilityElement = !item.isOn;
    self.accessibilityLabel = item.title;
    self.accessibilityValue = item.value ?: item.detail;
    self.accessibilityTraits = item.tap ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    if (!item.isOn) { if (!item.tap) self.selectionStyle = UITableViewCellSelectionStyleNone; return; }
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    UISwitch *sw = [UISwitch new];
    sw.onTintColor = PVToneTop(PVToneOrange);
    sw.on = item.isOn();
    sw.accessibilityLabel = item.title;
    [sw addAction:[UIAction actionWithHandler:^(UIAction *a) {
        UISwitch *s = a.sender;
        if (item.flip) item.flip(s.on);
    }] forControlEvents:UIControlEventValueChanged];
    self.accessoryView = sw;
}
@end

#pragma mark - Page

@implementation PVMenuController { NSArray<PVMenuSection *> *_all; }
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (NSArray<PVMenuSection *> *)sections { return @[]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.tintColor = PVToneTop(PVToneOrange);
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 58;
    self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self refresh]; }
- (void)refresh {
    _all = [self sections];
    [self.tableView reloadData];
}
- (void)open:(UIViewController *)page { if (page) [self.navigationController pushViewController:page animated:YES]; }
- (PVMenuItem *)itemAt:(NSIndexPath *)ip {
    PVMenuSection *s = _all[ip.section];
    return s.style == PVMenuRows ? s.items[ip.row] : nil;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return _all.count; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return _all[s].style == PVMenuRows ? _all[s].items.count : 1; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return _all[s].title; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s { return _all[s].footer; }
// Larger and darker than the system's own small grey capitals.
- (void)tableView:(UITableView *)t willDisplayHeaderView:(UIView *)view forSection:(NSInteger)s {
    if (![view isKindOfClass:UITableViewHeaderFooterView.class]) return;
    UILabel *label = ((UITableViewHeaderFooterView *)view).textLabel;
    label.text = _all[s].title;
    label.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    label.textColor = UIColor.labelColor;
}
- (void)tableView:(UITableView *)t willDisplayFooterView:(UIView *)view forSection:(NSInteger)s {
    if (![view isKindOfClass:UITableViewHeaderFooterView.class]) return;
    UILabel *label = ((UITableViewHeaderFooterView *)view).textLabel;
    label.font = [UIFont systemFontOfSize:14];
    label.textColor = UIColor.secondaryLabelColor;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    PVMenuItem *item = [self itemAt:ip];
    if (item) {
        PVMenuRowCell *c = [[PVMenuRowCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        [c fill:item];
        return c;
    }
    PVMenuBoardCell *c = [[PVMenuBoardCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    [c fill:_all[ip.section]];
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    PVMenuItem *item = [self itemAt:ip];
    if (item.tap) item.tap([t cellForRowAtIndexPath:ip] ?: t);
}
@end
