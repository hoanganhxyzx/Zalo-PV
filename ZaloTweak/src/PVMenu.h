// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// The settings pages of Zalỏ: a page is a list of sections, a section is plain rows,
// a board of on/off tiles, or a board of shortcuts.
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, PVTone) { PVToneOrange, PVToneBlue, PVToneGreen, PVTonePurple, PVTonePink, PVToneTeal, PVToneGray, PVToneRed };
typedef NS_ENUM(NSInteger, PVMenuStyle) { PVMenuRows, PVMenuTiles, PVMenuShortcuts };

/// How far a card of such a page stands from the edge of the screen.
FOUNDATION_EXPORT CGFloat PVPageInset(UITableView *table);
FOUNDATION_EXPORT UIImage *PVToneTile(NSString *symbol, PVTone tone);

@interface PVMenuItem : NSObject
@property (nonatomic, copy) NSString *symbol, *title, *detail, *value;
@property (nonatomic) PVTone tone;
@property (nonatomic, strong) UIImage *picture;        // in place of the symbol (a wallpaper)
@property (nonatomic) BOOL leaves;                     // shows the arrow
@property (nonatomic, copy) BOOL (^isOn)(void);        // an on/off item
@property (nonatomic, copy) void (^flip)(BOOL on);
@property (nonatomic, copy) void (^tap)(UIView *from);
@property (nonatomic, copy) double (^level)(void);     // a slider item, 0 to `most`
@property (nonatomic, copy) void (^slide)(double level, BOOL ended);
@property (nonatomic) double most;
@property (nonatomic, copy) UIColor *(^shade)(double level);   // laid over `picture` above the slider
+ (instancetype)row:(NSString *)title symbol:(NSString *)symbol tone:(PVTone)tone value:(NSString *)value tap:(void (^)(UIView *from))tap;
+ (instancetype)toggle:(NSString *)title symbol:(NSString *)symbol tone:(PVTone)tone detail:(NSString *)detail isOn:(BOOL (^)(void))isOn flip:(void (^)(BOOL on))flip;
+ (instancetype)slider:(NSString *)title symbol:(NSString *)symbol tone:(PVTone)tone level:(double (^)(void))level slide:(void (^)(double level, BOOL ended))slide;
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

/// A page made on the spot, raised from the bottom of the screen: large rows or tiles in
/// place of the system's action sheet, which iOS 26 squeezes into a corner. Each item
/// closes the page before it does its work.
FOUNDATION_EXPORT void PVMenuPresent(UIViewController *from, NSString *title, NSArray<PVMenuSection *> *sections);
