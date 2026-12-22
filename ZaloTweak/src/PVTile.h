// Zalo PV — iOSVN (iosvn.com.vn)
// Copyright (C) 2026 iOSVN
// SPDX-License-Identifier: GPL-3.0-or-later
//
// One icon for every settings row: a white glyph on a rounded tile, always the
// same size, so the titles line up (bare symbols all have different widths).
#import <UIKit/UIKit.h>

static inline UIImage *PVTileColored(NSString *symbol, UIColor *top, UIColor *bottom) {
    static NSCache *made; static dispatch_once_t once;
    dispatch_once(&once, ^{ made = [NSCache new]; });
    if (!symbol.length) return nil;
    NSString *key = [NSString stringWithFormat:@"%@|%@", symbol, top.description];
    UIImage *tile = [made objectForKey:key];
    if (tile) return tile;
    const CGFloat side = 32, room = 19;
    UIImage *glyph = [[UIImage systemImageNamed:symbol withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold]]
        imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
    if (!glyph) return nil;
    tile = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef c = ctx.CGContext;
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, side, side) cornerRadius:9] addClip];
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef fill = CGGradientCreateWithColors(space, (__bridge CFArrayRef)@[ (id)top.CGColor, (id)bottom.CGColor ], NULL);
        CGContextDrawLinearGradient(c, fill, CGPointZero, CGPointMake(0, side), 0);
        CGGradientRelease(fill); CGColorSpaceRelease(space);
        CGFloat k = MIN(1, room / MAX(glyph.size.width, glyph.size.height));
        CGSize s = CGSizeMake(glyph.size.width * k, glyph.size.height * k);
        [glyph drawInRect:CGRectMake((side - s.width) / 2, (side - s.height) / 2, s.width, s.height)];
    }];
    tile = [tile imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    [made setObject:tile forKey:key];
    return tile;
}
static inline UIImage *PVTile(NSString *symbol) {
    return PVTileColored(symbol, [UIColor colorWithRed:1.0 green:0.53 blue:0.20 alpha:1], [UIColor colorWithRed:0.95 green:0.35 blue:0.04 alpha:1]);
}
/// Recording, stopping and deleting.
static inline UIImage *PVTileRed(NSString *symbol) {
    return PVTileColored(symbol, [UIColor colorWithRed:1.0 green:0.36 blue:0.33 alpha:1], [UIColor colorWithRed:0.85 green:0.14 blue:0.14 alpha:1]);
}
