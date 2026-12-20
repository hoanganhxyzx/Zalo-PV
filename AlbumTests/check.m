// SPDX-License-Identifier: GPL-3.0-or-later
#import <AVFoundation/AVFoundation.h>
#import "PVAlbum.h"
int main(int argc,char **argv) {
    @autoreleasepool {
        if (argc != 2) return 2;
        NSURL *dir = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]] isDirectory:YES];
        for (NSString *name in @[@"short.ts",@"short.mp4",@"bad.ts",@"empty.mp4",@"missing.mp4"]) {
            NSURL *file = [dir URLByAppendingPathComponent:name];
            BOOL good = [name hasPrefix:@"short."];
            dispatch_semaphore_t wait = dispatch_semaphore_create(0);
            __block BOOL pass = NO;
            PVPrepareLocalMovie(file, ^(NSURL *ready, NSString *error) {
                if (good && ready && !error) {
                    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:ready options:nil];
                    NSLog(@"%@ video=%lu audio=%lu duration=%.3f",name,(unsigned long)[asset tracksWithMediaType:AVMediaTypeVideo].count,(unsigned long)[asset tracksWithMediaType:AVMediaTypeAudio].count,CMTimeGetSeconds(asset.duration));
                    pass = [asset tracksWithMediaType:AVMediaTypeVideo].count == 1 &&
                            [asset tracksWithMediaType:AVMediaTypeAudio].count == 1 &&
                            CMTimeGetSeconds(asset.duration) > 1.8 && CMTimeGetSeconds(asset.duration) < 2.3;
                    if ([name hasSuffix:@".ts"] && ![ready isEqual:file])
                        [NSFileManager.defaultManager copyItemAtURL:ready toURL:[dir URLByAppendingPathComponent:@"converted.mp4"] error:nil];
                } else pass = !good && !ready && error.length > 0;
                NSLog(@"%@ %@ %@",name,pass?@"PASS":@"FAIL",error ?: @"");
                dispatch_semaphore_signal(wait);
            });
            if (dispatch_semaphore_wait(wait,dispatch_time(DISPATCH_TIME_NOW,30*NSEC_PER_SEC)) || !pass) return 1;
        }
    }
    return 0;
}
