// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>
#import <Photos/Photos.h>
#import "PVAlbum.h"

@interface AlbumCheck : UIResponder <UIApplicationDelegate>
@property (strong,nonatomic) UIWindow *window;
@end

@implementation AlbumCheck
static void state(NSString *label) {
    NSURL *dir = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSString *line = [NSString stringWithFormat:@"%@ rw=%ld add=%ld",label,
        (long)[PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelReadWrite],
        (long)[PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelAddOnly]];
    [line writeToURL:[dir URLByAppendingPathComponent:@"step"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    state(@"started");
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [UIViewController new];
    [self.window makeKeyAndVisible];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
        NSURL *out = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
        NSURL *result = [out URLByAppendingPathComponent:@"album-status"];
        BOOL denied = [NSProcessInfo.processInfo.arguments containsObject:@"-denied"];
        PHAuthorizationStatus status = [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelReadWrite];
        state(@"permissions");
        if (status == PHAuthorizationStatusNotDetermined) return;
            dispatch_async(dispatch_get_main_queue(),^{
                NSUInteger before = denied ? 0 : [PHAsset fetchAssetsWithMediaType:PHAssetMediaTypeVideo options:nil].count;
                state(@"counted");
                NSURL *src = [NSBundle.mainBundle URLForResource:@"converted" withExtension:@"mp4"];
                PVSaveLocalMovie(src,NO,^(BOOL ok,NSString *message) {
                    state(message);
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
                        PHFetchResult *videos = denied ? nil : [PHAsset fetchAssetsWithMediaType:PHAssetMediaTypeVideo options:nil];
                        BOOL correct = denied ? (!ok && videos.count == before) : (ok && videos.count == before+1);
                        NSString *log = [NSString stringWithFormat:@"%@ before=%lu after=%lu denied=%d status=%ld %@",correct?@"PASS":@"FAIL",(unsigned long)before,(unsigned long)videos.count,denied,(long)status,message];
                        [log writeToURL:result atomically:YES encoding:NSUTF8StringEncoding error:nil];
                    });
                });
            });
    });
    return YES;
}
@end
int main(int argc,char **argv) {
    @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(AlbumCheck.class)); }
}
