#import "PVMedia.h"
#import "PVBookUI.h"
#import "PVLog.h"
#import <Photos/Photos.h>
#import <objc/runtime.h>

NSString *const PVAdsKeyBlock = @"pvads.block";
NSString *const PVMediaKeySave = @"pvmedia.save";

@implementation PVMedia {
    NSSet<Class> *_adClasses;
    NSMutableArray<NSDictionary *> *_videos;
    BOOL _block, _save;
}

+ (UIViewController *)videosController { return [NSClassFromString(@"PVVideosController") new]; }

+ (instancetype)shared {
    static PVMedia *m; static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [PVMedia new]; });
    return m;
}

- (void)start {
    [NSUserDefaults.standardUserDefaults registerDefaults:@{ PVAdsKeyBlock: @YES, PVMediaKeySave: @YES }];
    _videos = [NSMutableArray array];
    _block = [NSUserDefaults.standardUserDefaults boolForKey:PVAdsKeyBlock];
    _save = [NSUserDefaults.standardUserDefaults boolForKey:PVMediaKeySave];
    [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
        self->_block = [NSUserDefaults.standardUserDefaults boolForKey:PVAdsKeyBlock];
        self->_save = [NSUserDefaults.standardUserDefaults boolForKey:PVMediaKeySave];
    }];
    // Ad and promotion views in Zalo 26.12 (chat list banners, Nhật ký / Khám phá
    // feed ads, Video channel ads and sponsored comments).
    NSArray *names = @[
        @"AdsContentOverlayView", @"ZInstantFeedAdsView", @"ZAPromoteBanner", @"PromotionBubbleView", @"PromotionImageBubbleView",
        @"LocationOAAdsCell", @"GifAdsContentComponentController",
        @"_TtC8ZChannel16ZCHAdsBannerView", @"_TtC8ZChannel20ZCHCommentAdsBoxView", @"_TtC8ZChannel25ZCHNativeAdsContainerView",
        @"_TtC8ZChannel26ZCHCommentAdsContainerView", @"_TtC8ZChannel19ZCHNativeAdsBoxView", @"_TtC8ZChannel16ZCHAdsCTABoxView",
        @"_TtC8ZChannel23ZCHAdsCTAMessageBoxView", @"_TtC8ZChannel20ZCHAdsSponsorTagView", @"_TtC8ZChannel28ZCHPlayerCellVideoAdsCTAView",
        @"_TtC8ZChannel32ZCHPlayerCellPromotedCommentView", @"_TtC8ZChannel30ZCHLiveStreamPromoteBannerView",
        @"_TtC8ZChannel26ZCHLiveStreamPromotionView",
    ];
    NSMutableSet *set = [NSMutableSet set];
    for (NSString *n in names) { Class c = NSClassFromString(n); if (c) [set addObject:c]; }
    _adClasses = set;
    PVLog(@"ads: %lu of %lu ad view classes found", (unsigned long)set.count, (unsigned long)names.count);
}

- (BOOL)blockAds { return _block; }
- (BOOL)allowSave { return _save; }

- (BOOL)isAdView:(UIView *)v {
    if (!_adClasses.count) return NO;
    for (Class c = object_getClass(v); c && c != UIView.class; c = class_getSuperclass(c))
        if ([_adClasses containsObject:c]) return YES;
    return NO;
}

#pragma mark - Videos

- (void)noteVideoURL:(NSURL *)url {
    if (!url) return;
    NSString *ext = url.pathExtension.lowercaseString;
    if ([@[ @"m4a", @"aac", @"mp3", @"wav", @"amr", @"caf", @"opus" ] containsObject:ext]) return;   // voice messages
    if (![url.scheme hasPrefix:@"http"] && !url.isFileURL) return;
    @synchronized (self) {
        for (NSDictionary *v in _videos) if ([v[@"url"] isEqual:url]) { [_videos removeObject:v]; break; }
        [_videos insertObject:@{ @"url": url, @"at": NSDate.date } atIndex:0];
        if (_videos.count > 15) [_videos removeLastObject];
    }
}

- (NSArray *)recentVideos { @synchronized (self) { return [_videos copy]; } }

- (void)saveVideo:(NSURL *)url {
    if ([url.pathExtension.lowercaseString isEqualToString:@"m3u8"]) {
        [PVBookUI toast:@"Video này phát trực tuyến từng đoạn, chưa tải về được"];
        return;
    }
    [PVBookUI toast:@"Đang tải video…"];
    void (^toPhotos)(NSURL *) = ^(NSURL *file) {
        [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelReadWrite handler:^(PHAuthorizationStatus st) {
            if (st != PHAuthorizationStatusAuthorized && st != PHAuthorizationStatusLimited) {
                dispatch_async(dispatch_get_main_queue(), ^{ [PVBookUI toast:@"Hãy cho Zalo quyền truy cập Ảnh trong Cài đặt"]; });
                return;
            }
            [PHPhotoLibrary.sharedPhotoLibrary performChanges:^{
                [PHAssetChangeRequest creationRequestForAssetFromVideoAtFileURL:file];
            } completionHandler:^(BOOL ok, NSError *e) {
                if (!ok) PVLog(@"video: save failed %@", e);
                if (![file isEqual:url]) [NSFileManager.defaultManager removeItemAtURL:file error:nil];
                dispatch_async(dispatch_get_main_queue(), ^{ [PVBookUI toast:ok ? @"Đã lưu video vào Ảnh" : @"Không lưu được video này"]; });
            }];
        }];
    };
    if (url.isFileURL) { toPhotos(url); return; }
    [[NSURLSession.sharedSession downloadTaskWithURL:url completionHandler:^(NSURL *tmp, NSURLResponse *resp, NSError *err) {
        NSString *type = [(NSHTTPURLResponse *)resp MIMEType] ?: @"";
        if (!tmp || err || [type containsString:@"mpegurl"] || [type hasPrefix:@"text/"]) {
            PVLog(@"video: download failed %@ %@", err, type);
            dispatch_async(dispatch_get_main_queue(), ^{ [PVBookUI toast:@"Không tải được video này"]; });
            return;
        }
        NSString *ext = [type containsString:@"quicktime"] ? @"mov" : @"mp4";
        NSURL *dst = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:
                      [NSString stringWithFormat:@"ZaloPV-%@.%@", NSUUID.UUID.UUIDString, ext]];
        [NSFileManager.defaultManager moveItemAtURL:tmp toURL:dst error:nil];
        toPhotos(dst);
    }] resume];
}
@end

#pragma mark - Screen

@interface PVVideosController : UITableViewController
@end
@implementation PVVideosController { NSArray *_items; }
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Tải video"; self.view.tintColor = PVBizOrange(); }
- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; _items = PVMedia.shared.recentVideos; [self.tableView reloadData]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return s == 0 ? 1 : MAX(1, (NSInteger)_items.count); }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return s == 0 ? @"Story, ảnh, video Nhật ký" : @"Video vừa xem trong Zalo"; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) return @"Bật để Zalo hiện nút Lưu cho Story và ảnh/video ở Nhật ký của người khác. Mở Story → bấm ••• (góc trên) → Lưu. Đổi xong hãy tắt hẳn Zalo rồi mở lại.";
    return @"Cách khác: mở video ở Nhật ký, Khám phá, Story hoặc trong chat cho chạy vài giây, rồi vào đây chạm vào video mới nhất để lưu vào Ảnh.";
}
- (void)saveToggled:(UISwitch *)sw { [NSUserDefaults.standardUserDefaults setBool:sw.on forKey:PVMediaKeySave]; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    c.textLabel.font = [UIFont systemFontOfSize:18 weight:UIFontWeightSemibold];
    c.detailTextLabel.font = [UIFont systemFontOfSize:14];
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    c.imageView.tintColor = PVBizOrange();
    if (ip.section == 0) {
        c.textLabel.text = @"Cho phép lưu Story, ảnh, video";
        c.imageView.image = [UIImage systemImageNamed:@"square.and.arrow.down.fill"];
        UISwitch *sw = [UISwitch new]; sw.onTintColor = PVBizOrange();
        sw.on = PVMedia.shared.allowSave;
        [sw addTarget:self action:@selector(saveToggled:) forControlEvents:UIControlEventValueChanged];
        c.accessoryView = sw; c.selectionStyle = UITableViewCellSelectionStyleNone;
        return c;
    }
    if (!_items.count) {
        c.textLabel.text = @"Chưa có video nào";
        c.detailTextLabel.text = @"Mở một video trong Zalo trước";
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        return c;
    }
    NSDictionary *v = _items[ip.row];
    NSDateFormatter *f = [NSDateFormatter new]; f.dateFormat = @"HH:mm:ss";
    c.textLabel.text = [NSString stringWithFormat:@"%@Video lúc %@", ip.row == 0 ? @"Mới nhất · " : @"", [f stringFromDate:v[@"at"]]];
    NSURL *u = v[@"url"];
    c.detailTextLabel.text = u.isFileURL ? @"Đã có trên máy" : u.host;
    c.imageView.image = [UIImage systemImageNamed:@"arrow.down.circle.fill"];
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 1 && _items.count) [PVMedia.shared saveVideo:_items[ip.row][@"url"]];
}
@end

