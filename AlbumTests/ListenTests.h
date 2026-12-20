// SPDX-License-Identifier: GPL-3.0-or-later
#import "PVListen.h"
#import <AVFoundation/AVFoundation.h>

static void testControls(PVListen *screen, int remaining, void (^finish)(BOOL,NSString *)) {
    AVAudioPlayer *player = [screen valueForKey:@"player"];
    UIButton *play = [screen valueForKey:@"play"];
    UIButton *back = [screen valueForKey:@"back"];
    UIButton *ahead = [screen valueForKey:@"ahead"];
    UISlider *slider = [screen valueForKey:@"slider"];
    NSData *peaks = [[screen valueForKey:@"wave"] valueForKey:@"peaks"];
    if ((!player || !play.enabled || !peaks.length || !player.isPlaying) && remaining) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,200*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            testControls(screen,remaining-1,finish);
        });
        return;
    }
    if (!player.isPlaying || !peaks.length || !slider.enabled || !back.enabled || !ahead.enabled ||
        !play.window || fabs(player.duration-32)>0.2) {
        finish(NO,[NSString stringWithFormat:@"controls play=%d peaks=%lu duration=%.2f",player.isPlaying,(unsigned long)peaks.length,player.duration]);
        return;
    }
    void (^press)(UIButton *) = ^(UIButton *button) { [button sendActionsForControlEvents:UIControlEventTouchUpInside]; };
    press(play);
    if (player.isPlaying) { finish(NO,@"pause"); return; }
    press(back);
    if (player.currentTime>0.05) { finish(NO,@"rewind below zero"); return; }
    press(ahead);
    if (fabs(player.currentTime-10)>0.1) { finish(NO,@"forward 10"); return; }
    [slider sendActionsForControlEvents:UIControlEventTouchDown];
    slider.value = 21.25;
    [slider sendActionsForControlEvents:UIControlEventValueChanged];
    [slider sendActionsForControlEvents:UIControlEventTouchUpInside];
    if (player.isPlaying || fabs(player.currentTime-21.25)>0.1) { finish(NO,@"paused scrub"); return; }
    press(back);
    if (fabs(player.currentTime-11.25)>0.1) { finish(NO,@"back 10"); return; }
    [screen.view layoutIfNeeded];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:screen.view.bounds];
    NSData *png = [renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
        [screen.view drawViewHierarchyInRect:screen.view.bounds afterScreenUpdates:YES];
    }];
    NSURL *docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    [png writeToURL:[docs URLByAppendingPathComponent:@"listen.png"] atomically:YES];
    press(ahead); press(ahead); press(ahead);
    if (fabs(slider.value-32)>0.1 || player.isPlaying) { finish(NO,@"clamp end"); return; }
    press(play);
    if (!player.isPlaying || player.currentTime > 1) { finish(NO,@"replay"); return; }
    [slider sendActionsForControlEvents:UIControlEventTouchDown];
    slider.value = 7;
    [slider sendActionsForControlEvents:UIControlEventValueChanged];
    [slider sendActionsForControlEvents:UIControlEventTouchUpOutside];
    if (!player.isPlaying || fabs(player.currentTime-7)>0.4) { finish(NO,@"playing scrub"); return; }
    [screen dismissViewControllerAnimated:NO completion:^{
        finish(!player.isPlaying,@"audio waveform, pause, 10s skips, clamping, scrubbing, replay, close");
    }];
}

static void exerciseListen(UIViewController *root,void (^finish)(BOOL,NSString *)) {
    NSURL *url = [NSBundle.mainBundle URLForResource:@"audio" withExtension:@"wav"];
    PVListen *screen = [[PVListen alloc] initWithFile:url name:@"Bản ghi âm mẫu" date:[NSDate dateWithTimeIntervalSince1970:1777000000]
                                                canPlay:^BOOL{ return YES; }];
    [root presentViewController:screen animated:YES completion:^{
        testControls(screen,50,finish);
    }];
}
