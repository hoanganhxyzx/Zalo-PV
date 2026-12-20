// SPDX-License-Identifier: GPL-3.0-or-later
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import "PVAlbum.h"

// Call on the main queue, before the tapped cell can be reused.
AVAsset *PVCurrentAsset(UIView *cell, BOOL *ambiguous);
void PVSaveComposition(AVComposition *composition, PVAlbumCompletion completion);

static inline BOOL PVUsableMovieURL(NSURL *url) {
    if (![url isKindOfClass:NSURL.class]) return NO;
    if (url.isFileURL) return !url.hasDirectoryPath;
    return [url.scheme.lowercaseString isEqualToString:@"https"] && url.host.length &&
        !url.user && !url.password &&
        ![@[@"html",@"htm",@"json",@"jpg",@"jpeg",@"gif",@"png",@"mp3",@"m4a",@"aac",@"webp"] containsObject:url.pathExtension.lowercaseString];
}
