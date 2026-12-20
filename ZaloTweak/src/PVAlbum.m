// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVAlbum.h"
#import <Photos/Photos.h>
#import <AVFoundation/AVFoundation.h>
#ifdef PV_LOCAL_TS
extern int PVRemuxTS(const char *, const char *);
#endif

static void PVRemoveTemp(NSURL *file) {
    if (file.isFileURL && [file.URLByDeletingLastPathComponent.URLByStandardizingPath.path
        isEqualToString:[NSURL fileURLWithPath:NSTemporaryDirectory()].URLByStandardizingPath.path])
        [NSFileManager.defaultManager removeItemAtURL:file error:nil];
}

void PVPrepareLocalMovie(NSURL *file, void (^completion)(NSURL *, NSString *)) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
        @autoreleasepool {
            NSNumber *size = nil;
            if (!file.isFileURL || ![file getResourceValue:&size forKey:NSURLFileSizeKey error:nil] || !size.unsignedLongLongValue) {
                completion(nil, @"Tệp video trống hoặc không đọc được."); return;
            }
            NSURL *input = file;
            NSString *ext = file.pathExtension.lowercaseString;
            BOOL transport = [ext isEqualToString:@"ts"];
#ifdef PV_LOCAL_TS
            if (transport) {
                NSURL *mp4 = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:
                    [NSString stringWithFormat:@"PV-Movie-%@.mp4",NSUUID.UUID.UUIDString]];
                if (PVRemuxTS(file.fileSystemRepresentation,mp4.fileSystemRepresentation) != 0) {
                    PVRemoveTemp(mp4);
                    completion(nil,@"Không đóng gói được video này thành MP4."); return;
                }
                input = mp4;
                ext = @"mp4";
            }
#endif
            AVURLAsset *asset = [AVURLAsset URLAssetWithURL:input options:nil];
            if (asset.hasProtectedContent || ![asset tracksWithMediaType:AVMediaTypeVideo].count ||
                !CMTIME_IS_NUMERIC(asset.duration) || CMTimeGetSeconds(asset.duration) <= 0) {
                if (![file isEqual:input]) PVRemoveTemp(input);
                completion(nil,@"Không có hình ảnh video hợp lệ hoặc tệp được bảo vệ."); return;
            }
            if ([@[@"mp4",@"mov",@"m4v"] containsObject:ext]) { completion(input,nil); return; }
            AVAssetExportSession *s = [[AVAssetExportSession alloc] initWithAsset:asset presetName:AVAssetExportPresetPassthrough];
            if (![s.supportedFileTypes containsObject:AVFileTypeMPEG4]) {
                completion(nil,@"Định dạng này chưa lưu được vào Ảnh."); return;
            }
            NSURL *dst = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:
                [NSString stringWithFormat:@"PV-Export-%@.mp4",NSUUID.UUID.UUIDString]];
            s.outputURL = dst;
            s.outputFileType = AVFileTypeMPEG4;
            [s exportAsynchronouslyWithCompletionHandler:^{
                if (s.status == AVAssetExportSessionStatusCompleted) completion(dst,nil);
                else { PVRemoveTemp(dst); completion(nil,@"Không chuyển được video sang MP4."); }
            }];
        }
    });
}

void PVSaveLocalMovie(NSURL *file, BOOL temporary, PVAlbumCompletion completion) {
    PVPrepareLocalMovie(file, ^(NSURL *movie, NSString *error) {
        void (^done)(BOOL,NSString *) = ^(BOOL ok, NSString *message) {
            if (temporary) PVRemoveTemp(file);
            if (movie && ![movie isEqual:file]) PVRemoveTemp(movie);
            dispatch_async(dispatch_get_main_queue(), ^{ completion(ok,message); });
        };
        if (!movie) { done(NO,error); return; }
        NSDictionary *info = NSBundle.mainBundle.infoDictionary;
        PHAccessLevel level = [info[@"NSPhotoLibraryAddUsageDescription"] length] ? PHAccessLevelAddOnly : PHAccessLevelReadWrite;
        if (level == PHAccessLevelReadWrite && ![info[@"NSPhotoLibraryUsageDescription"] length]) {
            done(NO,@"Bản cài này thiếu mô tả quyền Ảnh."); return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [PHPhotoLibrary requestAuthorizationForAccessLevel:level handler:^(PHAuthorizationStatus status) {
                if (status != PHAuthorizationStatusAuthorized && status != PHAuthorizationStatusLimited) {
                    done(NO,@"Hãy cho phép thêm video vào Ảnh trong Cài đặt iPhone."); return;
                }
                __block BOOL created = NO;
                [PHPhotoLibrary.sharedPhotoLibrary performChanges:^{
                    PHAssetChangeRequest *request = [PHAssetChangeRequest creationRequestForAssetFromVideoAtFileURL:movie];
                    created = request.placeholderForCreatedAsset != nil;
                } completionHandler:^(BOOL ok, NSError *e) {
                    if (ok && created) done(YES,@"Đã lưu video vào Ảnh");
                    else done(NO,[NSString stringWithFormat:@"Ảnh không lưu được video. Mã lỗi %ld.",(long)e.code]);
                }];
            }];
        });
    });
}
