// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>

@interface PVOriginal : NSObject
+ (BOOL)cloudAvailable;
+ (NSInteger)albumQuality;
/// "Album luôn gửi ảnh gốc": photos chosen in a chat's album go out as files, byte for byte.
@property(class,nonatomic) BOOL albumAsFiles;
/// The photos of an album selection that can go as files; the others (videos, GIFs, edited in
/// Zalo, with a caption) come back in `rest`.
+ (NSArray *)photosIn:(NSArray *)items rest:(NSArray **)rest;
/// `instead` is called when a photo cannot be read: nothing has been sent then.
+ (void)sendAlbum:(NSArray *)items from:(UIViewController *)chat instead:(void (^)(void))instead;
+ (void)offerFrom:(UIViewController *)chat;
@end
