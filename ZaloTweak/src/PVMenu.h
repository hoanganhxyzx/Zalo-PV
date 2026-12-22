// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The settings pages of Zalỏ: a page is a list of sections, a section is plain rows,
// a board of on/off tiles, or a board of shortcuts.
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, PVTone) { PVToneOrange, PVToneBlue, PVToneGreen, PVTonePurple, PVTonePink, PVToneTeal, PVToneGray, PVToneRed };
typedef NS_ENUM(NSInteger, PVMenuStyle) { PVMenuRows, PVMenuTiles, PVMenuShortcuts };

FOUNDATION_EXPORT UIImage *PVToneTile(NSString *symbol, PVTone tone);

@interface PVMenuItem : NSObject
@property (nonatomic, copy) NSString *symbol, *title, *detail, *value;
@property (nonatomic) PVTone tone;
@property (nonatomic, strong) UIImage *picture;        // in place of the symbol (a wallpaper)
@property (nonatomic) BOOL leaves;                     // shows the arrow
@property (nonatomic, copy) BOOL (^isOn)(void);        // an on/off item
@property (nonatomic, copy) void (^flip)(BOOL on);
@property (nonatomic, copy) void (^tap)(UIView *from);
+ (instancetype)row:(NSString *)title symbol:(NSString *)symbol tone:(PVTone)tone value:(NSString *)value tap:(void (^)(UIView *from))tap;
+ (instancetype)toggle:(NSString *)title symbol:(NSString *)symbol tone:(PVTone)tone detail:(NSString *)detail isOn:(BOOL (^)(void))isOn flip:(void (^)(BOOL on))flip;
@end

@interface PVMenuSection : NSObject
@property (nonatomic, copy) NSString *title, *footer;
@property (nonatomic) PVMenuStyle style;
@property (nonatomic, copy) NSArray<PVMenuItem *> *items;
+ (instancetype)title:(NSString *)title style:(PVMenuStyle)style items:(NSArray<PVMenuItem *> *)items footer:(NSString *)footer;
@end

@interface PVMenuController : UITableViewController
- (NSArray<PVMenuSection *> *)sections;   // for a page to answer; asked again on every refresh
- (void)refresh;
- (void)open:(UIViewController *)page;
@end
