// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVListen.h"
#import <AVFoundation/AVFoundation.h>
#import <math.h>
#import <QuartzCore/QuartzCore.h>

enum { PVBars = 112 };
@interface PVWaveform : UIView
@property (nonatomic,copy) NSData *peaks;
@property (nonatomic) CGFloat fraction;
@end
@implementation PVWaveform {
    CAShapeLayer *_track, *_played;
    CALayer *_clip;
    CGSize _geometry;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _track = [CAShapeLayer layer];
        _played = [CAShapeLayer layer];
        _clip = [CALayer layer];
        _clip.masksToBounds = YES;
        [self.layer addSublayer:_track];
        [self.layer addSublayer:_clip];
        [_clip addSublayer:_played];
    }
    return self;
}
- (void)setPeaks:(NSData *)peaks {
    _peaks = [peaks copy]; _geometry = CGSizeZero;
    [self setNeedsLayout];
}
- (void)setFraction:(CGFloat)value {
    _fraction = MIN(1,MAX(0,value));
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _clip.frame = CGRectMake(0,0,self.bounds.size.width*_fraction,self.bounds.size.height);
    [CATransaction commit];
}
- (void)traitCollectionDidChange:(UITraitCollection *)old {
    [super traitCollectionDidChange:old]; [self setNeedsLayout];
}
- (void)tintColorDidChange { [super tintColorDidChange]; [self setNeedsLayout]; }
- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.peaks.length != PVBars*sizeof(float) || CGRectIsEmpty(self.bounds)) return;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _track.fillColor = UIColor.systemGray3Color.CGColor;
    _played.fillColor = self.tintColor.CGColor;
    if (!CGSizeEqualToSize(self.bounds.size,_geometry)) {
        _geometry = self.bounds.size;
        CGFloat h = _geometry.height, step = _geometry.width/PVBars;
        const float *peaks = self.peaks.bytes;
        UIBezierPath *path = [UIBezierPath bezierPath];
        for (int i=0;i<PVBars;i++) {
            CGFloat bar = MAX(2.5,(h-4)*sqrt(peaks[i]));
            [path appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake((i+0.16)*step,(h-bar)/2,step*0.68,bar)
                                                           cornerRadius:step*0.34]];
        }
        _track.frame = _played.frame = self.bounds;
        _track.path = _played.path = path.CGPath;
        self.fraction = _fraction;
    }
    [CATransaction commit];
}
@end

// Decode bounded blocks. Never load a long recording into memory as a whole.
static NSData *PVPeaks(NSURL *url) {
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:url commonFormat:AVAudioPCMFormatFloat32 interleaved:NO error:nil];
    AVAudioFramePosition length = file.length;
    if (length < 1) return nil;
    AVAudioPCMBuffer *pcm = [[AVAudioPCMBuffer alloc] initWithPCMFormat:file.processingFormat frameCapacity:4096];
    float peaks[PVBars] = {0}, maxPeak = 0.001f;
    for (int i=0;i<PVBars;i++) {
        AVAudioFramePosition start = i*length/PVBars;
        if (file.framePosition != start) file.framePosition = start;
        AVAudioFrameCount count = (AVAudioFrameCount)MIN(4096,MAX(1,length/PVBars));
        if (![file readIntoBuffer:pcm frameCount:count error:nil] || !pcm.floatChannelData) continue;
        for (unsigned ch=0;ch<pcm.format.channelCount;ch++) {
            float *samples = pcm.floatChannelData[ch];
            for (unsigned j=0;j<pcm.frameLength;j++) peaks[i] = fmaxf(peaks[i],fabsf(samples[j]));
        }
        maxPeak = fmaxf(maxPeak,peaks[i]);
    }
    for (int i=0;i<PVBars;i++) peaks[i] /= maxPeak;
    return [NSData dataWithBytes:peaks length:sizeof(peaks)];
}

static NSString *PVClock(NSTimeInterval t) {
    NSInteger seconds = isfinite(t) ? MAX(0,(NSInteger)t) : 0;
    if (seconds >= 3600) return [NSString stringWithFormat:@"%ld:%02ld:%02ld",(long)seconds/3600,(long)(seconds/60)%60,(long)seconds%60];
    return [NSString stringWithFormat:@"%02ld:%02ld",(long)seconds/60,(long)seconds%60];
}

@interface PVListen () <AVAudioPlayerDelegate>
@end
@implementation PVListen {
    NSURL *_file;
    NSString *_name, *_dateText;
    BOOL (^_allowed)(void);
    AVAudioPlayer *_player;
    PVWaveform *_wave;
    UISlider *_slider;
    UILabel *_elapsed, *_remaining, *_detail;
    UIButton *_play, *_back, *_ahead;
    CADisplayLink *_display;
    NSInteger _shownSecond, _leftSecond;
    BOOL _dragging, _resume, _ended, _visible, _hasSession;
    AVAudioSessionCategory _previousCategory;
    AVAudioSessionMode _previousMode;
    AVAudioSessionCategoryOptions _previousOptions;
}
- (instancetype)initWithFile:(NSURL *)file name:(NSString *)name date:(NSDate *)date canPlay:(BOOL (^)(void))allowed {
    if ((self = [super init])) {
        _file = file; _name = name.length ? name.copy : @"Bản ghi âm";
        _dateText = date ? [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle] : @"";
        _allowed = [allowed copy];
        self.modalPresentationStyle = UIModalPresentationPageSheet;
        self.sheetPresentationController.detents = @[UISheetPresentationControllerDetent.mediumDetent,UISheetPresentationControllerDetent.largeDetent];
        self.sheetPresentationController.prefersGrabberVisible = YES;
    }
    return self;
}
- (UIButton *)control:(NSString *)symbol label:(NSString *)text action:(SEL)action size:(CGFloat)size {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.accessibilityLabel = text;
    b.accessibilityIdentifier = symbol;
    b.tintColor = UIColor.labelColor;
    [b setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightMedium]
                     forImageInState:UIControlStateNormal];
    [b setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [b.widthAnchor constraintGreaterThanOrEqualToConstant:52].active = YES;
    [b.heightAnchor constraintGreaterThanOrEqualToConstant:50].active = YES;
    return b;
}
- (UILabel *)clockLabel {
    UILabel *label = [UILabel new];
    label.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightMedium];
    label.textColor = UIColor.secondaryLabelColor;
    return label;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.view.tintColor = UIColor.systemOrangeColor;
    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setTitle:@"Xong" forState:UIControlStateNormal];
    close.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    [close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    UILabel *title = [UILabel new];
    title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle2];
    title.adjustsFontForContentSizeCategory = YES;
    title.text = _name; title.numberOfLines = 2; title.textAlignment = NSTextAlignmentCenter;
    _detail = [self clockLabel]; _detail.textAlignment = NSTextAlignmentCenter; _detail.text = _dateText;
    _detail.numberOfLines = 2;
    _wave = [PVWaveform new];
    _wave.backgroundColor = UIColor.clearColor;
    _wave.contentMode = UIViewContentModeRedraw;
    _slider = [UISlider new];
    _slider.accessibilityLabel = @"Vị trí phát";
    _slider.enabled = NO;
    [_slider addTarget:self action:@selector(beginDrag) forControlEvents:UIControlEventTouchDown];
    [_slider addTarget:self action:@selector(changeTime) forControlEvents:UIControlEventValueChanged];
    [_slider addTarget:self action:@selector(endDrag) forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];
    _elapsed = [self clockLabel]; _remaining = [self clockLabel];
    _shownSecond = _leftSecond = -1;
    _elapsed.text = @"00:00"; _remaining.text = @"−00:00";
    UIStackView *time = [[UIStackView alloc] initWithArrangedSubviews:@[_elapsed,_remaining]];
    time.distribution = UIStackViewDistributionEqualSpacing;
    _back = [self control:@"gobackward.10" label:@"Lùi 10 giây" action:@selector(skipBack) size:29];
    _ahead = [self control:@"goforward.10" label:@"Tiến 10 giây" action:@selector(skipAhead) size:29];
    _play = [self control:@"play.circle.fill" label:@"Phát" action:@selector(toggle) size:64];
    _play.tintColor = self.view.tintColor;
    _back.enabled = _ahead.enabled = _play.enabled = NO;
    UIStackView *controls = [[UIStackView alloc] initWithArrangedSubviews:@[_back,_play,_ahead]];
    controls.distribution = UIStackViewDistributionFillEqually;
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[title,_detail,_wave,_slider,time,controls]];
    stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 5;
    [stack setCustomSpacing:15 afterView:_detail];
    [stack setCustomSpacing:12 afterView:time];
    UIScrollView *scroll = [UIScrollView new];
    for (UIView *v in @[close,scroll,stack]) v.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:close]; [self.view addSubview:scroll]; [scroll addSubview:stack];
    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    UILayoutGuide *c = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [close.topAnchor constraintEqualToAnchor:g.topAnchor constant:6],
        [close.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-16],
        [close.heightAnchor constraintEqualToConstant:44], [close.widthAnchor constraintGreaterThanOrEqualToConstant:52],
        [scroll.topAnchor constraintEqualToAnchor:close.bottomAnchor], [scroll.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:g.trailingAnchor], [scroll.bottomAnchor constraintEqualToAnchor:g.bottomAnchor],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-48],
        [stack.leadingAnchor constraintEqualToAnchor:c.leadingAnchor constant:24],
        [stack.trailingAnchor constraintEqualToAnchor:c.trailingAnchor constant:-24],
        [stack.topAnchor constraintEqualToAnchor:c.topAnchor constant:4], [stack.bottomAnchor constraintEqualToAnchor:c.bottomAnchor constant:-14],
        [_wave.heightAnchor constraintEqualToConstant:72], [_slider.heightAnchor constraintEqualToConstant:38],
        [controls.heightAnchor constraintEqualToConstant:76]
    ]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(interruption:) name:AVAudioSessionInterruptionNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(routeChanged:) name:AVAudioSessionRouteChangeNotification object:nil];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    _visible = YES;
    if (_player) return;
    NSURL *url = _file;
    __weak PVListen *weak = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        AVAudioPlayer *player = url.isFileURL ? [[AVAudioPlayer alloc] initWithContentsOfURL:url error:nil] : nil;
        dispatch_async(dispatch_get_main_queue(),^{
            PVListen *owner = weak;
            if (!owner || !owner->_visible || owner->_player) return;
            if (!player || player.duration <= 0 || !isfinite(player.duration)) {
                owner->_detail.text = @"Không đọc được bản ghi này."; return;
            }
            owner->_player = player; player.delegate = owner;
            owner->_slider.maximumValue = player.duration;
            owner->_slider.enabled = owner->_back.enabled = owner->_ahead.enabled = owner->_play.enabled = YES;
            [owner start];
        });
        NSData *peaks = player ? PVPeaks(url) : nil;
        dispatch_async(dispatch_get_main_queue(),^{
            PVListen *owner = weak;
            if (owner) { owner->_wave.peaks = peaks; }
        });
    });
}
- (void)showTime:(double)t {
    NSInteger elapsed = (NSInteger)t;
    NSInteger left = (NSInteger)ceil(MAX(0,_player.duration-t));
    if (elapsed != _shownSecond) {
        _shownSecond = elapsed;
        _elapsed.text = PVClock(t);
        _slider.accessibilityValue = _elapsed.text;
    }
    if (left != _leftSecond) {
        _leftSecond = left;
        _remaining.text = [@"−" stringByAppendingString:PVClock(left)];
    }
    _wave.fraction = t / MAX(0.001,_player.duration);
    if (!_dragging) _slider.value = t;
}
- (void)frameTick:(CADisplayLink *)display {
    if (!_visible || !_allowed()) { [self pause]; return; }
    if (!_dragging) [self showTime:_player.currentTime];
}
- (void)refresh {
    BOOL playing = _player.isPlaying;
    [_play setImage:[UIImage systemImageNamed:playing ? @"pause.circle.fill" : @"play.circle.fill"] forState:UIControlStateNormal];
    _play.accessibilityLabel = playing ? @"Tạm dừng" : (_ended ? @"Phát lại" : @"Phát");
    [self showTime:_ended ? _player.duration : _player.currentTime];
}
- (void)start {
    if (!_player || !_visible || !_allowed()) { _detail.text = @"Không phát khi đang ghi âm."; return; }
    AVAudioSession *session = AVAudioSession.sharedInstance;
    if (!_hasSession) {
        _previousCategory = session.category; _previousMode = session.mode; _previousOptions = session.categoryOptions;
        _hasSession = YES;
    }
    if (![session setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault options:0 error:nil] ||
        ![session setActive:YES error:nil]) { _detail.text = @"Chưa mở được âm thanh. Hãy thử lại."; return; }
    if (_ended) { _player.currentTime = 0; _ended = NO; }
    if (![_player play]) { _detail.text = @"Không phát được bản ghi."; return; }
    _detail.text = _dateText;
    [_display invalidate];
    _display = [CADisplayLink displayLinkWithTarget:self selector:@selector(frameTick:)];
    _display.preferredFrameRateRange = CAFrameRateRangeMake(24,60,60);
    [_display addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [self refresh];
}
- (void)pause { [_display invalidate]; _display = nil; [_player pause]; [self refresh]; }
- (void)toggle { if (_player.isPlaying) [self pause]; else [self start]; }
- (void)seek:(double)t {
    t = MIN(MAX(0,t),_player.duration);
    _ended = t >= _player.duration-0.001;
    if (_ended) [self pause];
    _player.currentTime = _ended ? 0 : t;
    [self refresh];
}
- (void)skipBack { [self seek:(_ended ? _player.duration : _player.currentTime)-10]; }
- (void)skipAhead { [self seek:(_ended ? _player.duration : _player.currentTime)+10]; }
- (void)beginDrag {
    _resume = _player.isPlaying; _dragging = YES; [self pause];
}
- (void)changeTime {
    if (_dragging) [self showTime:_slider.value]; else [self seek:_slider.value];
}
- (void)endDrag {
    if (!_dragging) return;
    _dragging = NO; [self seek:_slider.value];
    if (_resume && !_ended) [self start];
    _resume = NO;
}
- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(),^{ [self audioPlayerDidFinishPlaying:player successfully:flag]; });
        return;
    }
    if (player != _player || !_visible) return;
    _ended = flag;
    [self pause];
    if (!flag) _detail.text = @"Phát bản ghi bị gián đoạn.";
}
- (void)interruption:(NSNotification *)note {
    if ([note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue] == AVAudioSessionInterruptionTypeBegan)
        dispatch_async(dispatch_get_main_queue(),^{ self->_resume = NO; [self pause]; });
}
- (void)routeChanged:(NSNotification *)note {
    if ([note.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue] == AVAudioSessionRouteChangeReasonOldDeviceUnavailable)
        dispatch_async(dispatch_get_main_queue(),^{ self->_resume = NO; [self pause]; });
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    _visible = NO; _resume = NO;
    [self pause];
    AVAudioSession *session = AVAudioSession.sharedInstance;
    if (_hasSession && _allowed() && [session.category isEqual:AVAudioSessionCategoryPlayback]) {
        [session setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
        [session setCategory:_previousCategory mode:_previousMode options:_previousOptions error:nil];
    }
    _hasSession = NO;
}
- (void)dealloc { [_display invalidate]; [_player stop]; }
@end
