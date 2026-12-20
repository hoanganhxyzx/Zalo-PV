#import <UIKit/UIKit.h>

extern NSString *const PVAdsKeyBlock;    // BOOL, default YES
extern NSString *const PVMediaKeySave;   // BOOL, default YES

/// Chặn quảng cáo (hides Zalo's ad and promotion views) and
/// Tải video (remembers videos played in Zalo and saves one to Photos).
@interface PVMedia : NSObject
+ (instancetype)shared;
- (void)start;
@property (nonatomic, readonly) BOOL blockAds;
/// Zalo's own "Lưu" for others' Stories and Nhật ký photos/videos.
@property (nonatomic, readonly) BOOL allowSave;
- (BOOL)isAdView:(UIView *)v;
/// A video Zalo is about to play.
- (void)noteVideoURL:(NSURL *)url;
/// {url, at} of videos played lately, newest first.
- (NSArray<NSDictionary *> *)recentVideos;
- (void)saveVideo:(NSURL *)url;
+ (UIViewController *)videosController;
@end
