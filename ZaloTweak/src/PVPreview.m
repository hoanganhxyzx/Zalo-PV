// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVPreview.h"
#import "PVClip.h"
#import <AVKit/AVKit.h>

@implementation PVPreview {
    NSArray<NSURL *> *_urls;
    NSUInteger _index;
    BOOL _unverified;
    AVPlayerViewController *_movie;
    UIButton *_save;
    UILabel *_label;
    UIBarButtonItem *_prev, *_next;
    void (^_select)(NSURL *);
    void (^_browse)(void);
}
- (instancetype)initWithMovies:(NSArray<NSURL *> *)urls
                       onSelect:(void (^)(NSURL *))select
                       onBrowse:(void (^)(void))browse {
    if ((self = [super init])) {
        _urls = [urls copy]; _select = [select copy]; _browse = [browse copy];
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Tệp" style:UIBarButtonItemStylePlain target:self action:@selector(files)];
    _movie = [AVPlayerViewController new];
    _movie.allowsPictureInPicturePlayback = NO;
    [self addChildViewController:_movie];
    _label = [UILabel new];
    _label.textAlignment = NSTextAlignmentCenter;
    _label.numberOfLines = 2;
    _label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    _label.textColor = UIColor.secondaryLabelColor;
    _save = [UIButton buttonWithType:UIButtonTypeSystem];
    _save.configuration = [UIButtonConfiguration filledButtonConfiguration];
    [_save setTitle:@"Lưu clip này vào Ảnh" forState:UIControlStateNormal];
    [_save addTarget:self action:@selector(confirm) forControlEvents:UIControlEventTouchUpInside];
    _prev = [[UIBarButtonItem alloc] initWithTitle:@"‹ Trước" style:UIBarButtonItemStylePlain target:self action:@selector(previous)];
    _next = [[UIBarButtonItem alloc] initWithTitle:@"Sau ›" style:UIBarButtonItemStylePlain target:self action:@selector(next)];
    UIToolbar *bar = [UIToolbar new];
    bar.items = @[_prev,[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil],_next];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[_movie.view,_label,bar,_save]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:16],
        [stack.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-16],
        [stack.topAnchor constraintEqualToAnchor:g.topAnchor constant:8],
        [stack.bottomAnchor constraintEqualToAnchor:g.bottomAnchor constant:-12],
        [bar.heightAnchor constraintEqualToConstant:44], [_save.heightAnchor constraintEqualToConstant:48]
    ]];
    [_movie didMoveToParentViewController:self];
    [self showMovie];
}
- (void)showMovie {
    self.title = [NSString stringWithFormat:@"Clip %lu / %lu",(unsigned long)_index+1,(unsigned long)_urls.count];
    _prev.enabled = _index > 0;
    _next.enabled = _index+1 < _urls.count;
    _save.enabled = NO;
    _unverified = NO;
    [_save setTitle:@"Lưu clip này vào Ảnh" forState:UIControlStateNormal];
    _label.text = @"Đang mở bản xem trước…";
    [_movie.player pause];
    _movie.player = [AVPlayer playerWithURL:_urls[_index]];
    _movie.player.muted = YES;
    [_movie.player play];
    if ([_urls[_index].pathExtension.lowercaseString isEqualToString:@"ts"]) [self offerUnverified];
    [self checkItem:_movie.player.currentItem remaining:40];
}
- (void)offerUnverified {
    _unverified = YES;
    _label.text = @"Chưa xem trước được. Ứng dụng sẽ kiểm tra tệp trước khi thêm vào Ảnh.";
    [_save setTitle:@"Thử lưu vào Ảnh" forState:UIControlStateNormal];
    _save.enabled = YES;
}
- (void)checkItem:(AVPlayerItem *)item remaining:(NSUInteger)n {
    if (!item || item != _movie.player.currentItem) return;
    if (item.status == AVPlayerItemStatusFailed || !n) {
        [self offerUnverified]; return;
    }
    if (item.status == AVPlayerItemStatusReadyToPlay && _movie.readyForDisplay) {
        _unverified = NO;
        [_save setTitle:@"Lưu clip này vào Ảnh" forState:UIControlStateNormal];
        _label.text = @"Kiểm tra đúng clip trước khi lưu. Danh sách có cả video tải trước.";
        _save.enabled = YES; return;
    }
    __weak PVPreview *weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,200*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        [weak checkItem:item remaining:n-1];
    });
}
- (void)previous { if (_index) { _index--; [self showMovie]; } }
- (void)next { if (_index+1 < _urls.count) { _index++; [self showMovie]; } }
- (void)cancel { [_movie.player pause]; [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)files { [_movie.player pause]; [self dismissViewControllerAnimated:YES completion:_browse]; }
- (void)confirm {
    if (!_save.enabled || self.isBeingDismissed || self.presentedViewController) return;
    NSURL *selected = _urls[_index];
    if (!_unverified) { [self acceptMovie:selected]; return; }
    NSString *origin = selected.isFileURL ? @"Tệp trên máy" : selected.host;
    NSString *detail = [NSString stringWithFormat:@"%@ · %@. Chưa xác nhận được hình ảnh. Clip này có thể là video tải trước. Bạn vẫn muốn thử lưu?",self.title,origin];
    UIAlertController *ask = [UIAlertController alertControllerWithTitle:@"Xác nhận video" message:detail preferredStyle:UIAlertControllerStyleAlert];
    [ask addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [ask addAction:[UIAlertAction actionWithTitle:@"Thử lưu" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self acceptMovie:selected];
    }]];
    [self presentViewController:ask animated:YES completion:nil];
}
- (void)acceptMovie:(NSURL *)selected {
    if (!_save.enabled || ![selected isEqual:_urls[_index]]) return;
    _save.enabled = NO;
    [_movie.player pause];
    void (^done)(NSURL *) = _select;
    UINavigationController *nav = self.navigationController;
    [nav.presentingViewController dismissViewControllerAnimated:YES completion:^{ done(selected); }];
}
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (!self.view.window) [_movie.player pause];
}
@end
