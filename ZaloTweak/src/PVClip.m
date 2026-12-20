// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVClip.h"

// Only consider the visible playback area. A sibling may render the video
// behind the cell, but another cell or an off-screen preload isn't a match.
static void PVCollectPlayers(CALayer *layer, UIView *cell, CGPoint center, unsigned depth,
                             NSMutableSet<AVPlayerItem *> *items) {
    if (depth > 24 || items.count > 1 || layer.hidden || layer.opacity < 0.01) return;
    CGPoint p = [layer convertPoint:center fromLayer:cell.layer];
    BOOL covers = CGRectContainsPoint(layer.bounds,p);
    if (!covers && layer.masksToBounds) return;
    if (layer != cell.layer && ([layer.delegate isKindOfClass:UICollectionViewCell.class] ||
        [layer.delegate isKindOfClass:UITableViewCell.class])) return;
    if (covers && [layer isKindOfClass:AVPlayerLayer.class]) {
        AVPlayerItem *item = ((AVPlayerLayer *)layer).player.currentItem;
        if (item && item.status != AVPlayerItemStatusFailed) [items addObject:item];
    }
    for (CALayer *child in layer.sublayers) PVCollectPlayers(child,cell,center,depth+1,items);
}

AVAsset *PVCurrentAsset(UIView *cell, BOOL *ambiguous) {
    *ambiguous = NO;
    if (!cell.window || cell.hidden || cell.alpha < 0.01) return nil;
    CGRect visible = CGRectIntersection(cell.bounds,[cell convertRect:cell.window.bounds fromView:cell.window]);
    if (CGRectIsEmpty(visible)) return nil;
    CGPoint center = CGPointMake(CGRectGetMidX(visible),CGRectGetMidY(visible));
    NSMutableSet *items = [NSMutableSet set];
    PVCollectPlayers(cell.layer,cell,center,0,items);
    if (!items.count && [cell.superview isKindOfClass:UIScrollView.class]) {
        for (CALayer *s in cell.superview.layer.sublayers)
            if (s != cell.layer) PVCollectPlayers(s,cell,center,0,items);
    }
    *ambiguous = items.count > 1;
    return items.count == 1 ? [(AVPlayerItem *)items.anyObject asset] : nil;
}

void PVSaveComposition(AVComposition *composition, PVAlbumCompletion completion) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        if (composition.hasProtectedContent || !composition.exportable ||
            ![composition tracksWithMediaType:AVMediaTypeVideo].count) {
            completion(NO,@"Trình phát không cho xuất video này."); return;
        }
        AVAssetExportSession *session = [[AVAssetExportSession alloc] initWithAsset:composition
            presetName:AVAssetExportPresetPassthrough];
        BOOL mp4 = [session.supportedFileTypes containsObject:AVFileTypeMPEG4];
        if (!mp4 && ![session.supportedFileTypes containsObject:AVFileTypeQuickTimeMovie]) {
            completion(NO,@"Video này không hỗ trợ xuất nguyên chất lượng."); return;
        }
        NSURL *dst = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:
            [NSString stringWithFormat:@"PV-Clip-%@.%@",NSUUID.UUID.UUIDString,mp4 ? @"mp4" : @"mov"]];
        session.outputURL = dst;
        session.outputFileType = mp4 ? AVFileTypeMPEG4 : AVFileTypeQuickTimeMovie;
        [session exportAsynchronouslyWithCompletionHandler:^{
            if (session.status == AVAssetExportSessionStatusCompleted) {
                PVSaveLocalMovie(dst,YES,completion);
            } else {
                [NSFileManager.defaultManager removeItemAtURL:dst error:nil];
                completion(NO,@"Không xuất được video. Hãy thử chọn bản gốc trong Tệp.");
            }
        }];
    });
}
