// SPDX-License-Identifier: GPL-3.0-or-later
#import <Foundation/Foundation.h>
typedef void (^PVAlbumCompletion)(BOOL, NSString *);
void PVSaveLocalMovie(NSURL *file, BOOL temporary, PVAlbumCompletion completion);
void PVPrepareLocalMovie(NSURL *file, void (^completion)(NSURL *, NSString *));
