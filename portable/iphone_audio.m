// In-memory Pandora playback. AVFAudio owns decoding, clocking and routing.
// The macOS build of this file exercises the same player in the offline test.
#import <AVFAudio/AVFAudio.h>
#import <TargetConditionals.h>
#import "iphone_spectrum.h"
#if MICROPANDORA_CARPLAY
#import "carvideo.h"
#endif
#if TARGET_OS_IOS
#import <UIKit/UIKit.h>
#endif

typedef void (*RadioEvent)(uint64_t, const char *, int64_t);

@interface RadioPlayer : NSObject <AVAudioPlayerDelegate>
@property(nonatomic) RadioEvent notify;
@property(nonatomic) uint64_t token;
@property(nonatomic) float level;
@property(nonatomic) BOOL paused;
@property(nonatomic) BOOL active;
@property(nonatomic) AVAudioPlayer *player;
@property(nonatomic) RadioSpectrum *visualizer;
@property(nonatomic) dispatch_source_t clock;
#if MICROPANDORA_CARPLAY
@property(nonatomic) BOOL watching;
#endif
#if TARGET_OS_IOS
@property(nonatomic) UIBackgroundTaskIdentifier handoff;
@property(nonatomic) BOOL requested;
#endif
@end

@implementation RadioPlayer

#if TARGET_OS_IOS
- (instancetype)init {
    if ((self = [super init])) {
        _handoff = UIBackgroundTaskInvalid;
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        AVAudioSession *session = AVAudioSession.sharedInstance;
        [center addObserver:self selector:@selector(routeChanged:) name:AVAudioSessionRouteChangeNotification object:session];
        [center addObserver:self selector:@selector(reset:) name:AVAudioSessionMediaServicesWereResetNotification object:session];
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 270000
        if (@available(iOS 27, *)) {
            [center addObserver:self selector:@selector(inactive:) name:AVAudioSessionDidBecomeInactiveNotification object:session];
            [center addObserver:self selector:@selector(recommendation:) name:AVAudioSessionResumptionRecommendationNotification object:session];
            return self;
        }
#endif
        [center addObserver:self selector:@selector(interruption:) name:AVAudioSessionInterruptionNotification object:session];
    }
    return self;
}

- (void)interrupt:(BOOL)disconnected {
    self.active = NO;
    if (!self.token || (self.paused && !disconnected)) return;
    [self pausePlayback];
    self.notify(self.token, disconnected ? "disconnected" : "interrupted", 0);
}

- (void)interruption:(NSNotification *)notification {
    NSDictionary *info = notification.userInfo;
    if ([info[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue] == AVAudioSessionInterruptionTypeBegan) {
        [self interrupt:[info[AVAudioSessionInterruptionReasonKey] unsignedIntegerValue] ==
                        AVAudioSessionInterruptionReasonRouteDisconnected];
    } else if (self.token && ([info[AVAudioSessionInterruptionOptionKey] unsignedIntegerValue] &
                               AVAudioSessionInterruptionOptionShouldResume)) {
        self.notify(self.token, "resume-allowed", 0);
    }
}

#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 270000
- (void)inactive:(NSNotification *)notification API_AVAILABLE(ios(27.0)) {
    AVAudioSessionDeactivationContext *context = notification.userInfo[AVAudioSessionDeactivationContextKey];
    if (context.interruptionContext)
        [self interrupt:context.interruptionContext.reason == AVAudioSessionInterruptionReasonRouteDisconnected];
}

- (void)recommendation:(NSNotification *)notification API_AVAILABLE(ios(27.0)) {
    AVAudioSessionResumptionContext *context = notification.userInfo[AVAudioSessionResumptionContextKey];
    if (self.token && context.recommendation == AVAudioSessionResumptionRecommendationShouldResume)
        self.notify(self.token, "resume-allowed", 0);
}
#endif

- (void)routeChanged:(NSNotification *)notification {
    // iOS owns route transitions. Don't reopen a device when AirPods connect.
    if ([notification.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue] !=
        AVAudioSessionRouteChangeReasonOldDeviceUnavailable) return;
    dispatch_async(dispatch_get_main_queue(), ^{ [self interrupt:YES]; });
}

- (void)reset:(NSNotification *)notification {
    self.active = NO;
    if (!self.token) return;
    [self discardPlayer];
    self.paused = YES;
    [self endHandoff];
    self.notify(self.token, "reset", 0);
}
#endif

- (void)beginHandoff {
#if TARGET_OS_IOS
    // Pandora's normal end event returns the next authorized song or ad.
    // Request time *before* playback goes silent, then cover the network gap.
    if (self.requested) return;
    self.requested = YES;
    __block UIBackgroundTaskIdentifier task = UIBackgroundTaskInvalid;
    task = [UIApplication.sharedApplication beginBackgroundTaskWithName:@"Load next Pandora item"
        expirationHandler:^{
            if (self.handoff == task) [self endHandoff];
        }];
    self.handoff = task;
#endif
}

- (void)endHandoff {
#if TARGET_OS_IOS
    UIBackgroundTaskIdentifier task = self.handoff;
    self.handoff = UIBackgroundTaskInvalid;
    if (task != UIBackgroundTaskInvalid) [UIApplication.sharedApplication endBackgroundTask:task];
#endif
}

- (void)endClock {
    if (self.clock) dispatch_source_cancel(self.clock);
    self.clock = nil;
}

#if MICROPANDORA_CARPLAY
// Keep the buffered AVAudioPlayer for a network-free, same-position return.
// Only one transport ever plays. Both follow this player's native clock and
// interruption handling even when the phone's Qt scene is suspended.
- (void)restoreAudio {
    double seconds = stopCarVideo();
    if (!self.watching) return;
    self.watching = NO;
    if (seconds >= 0) self.player.currentTime = seconds;
    if (!self.paused) [self play];
}

- (void)carVideo:(NSString *)action {
    if (!self.player) return;
    if ([action isEqual:@"render"]) {
        NSData *data = self.player.data;
        prepareCarVideo(data.bytes, data.length);
    } else if ([action isEqual:@"watch"] && !self.watching) {
        [self.player pause];
        self.watching = YES;
        if (carVideoClock(self.player.currentTime, self.paused, self.level) < 0) [self restoreAudio];
    } else if ([action isEqual:@"audioOnly"]) {
        [self restoreAudio];
    }
}
#endif

- (void)tick {
    AVAudioPlayer *player = self.player;
    if (!player || self.paused) return;
    NSTimeInterval seconds = player.currentTime;
#if MICROPANDORA_CARPLAY
    if (self.watching) {
        seconds = carVideoClock(-1, NO, self.level);
        if (seconds == -2) {
            [self audioPlayerDidFinishPlaying:player successfully:YES];
            return;
        }
        if (seconds < 0) {
            [self restoreAudio];
            return;
        }
    } else
#endif
    if (!player.isPlaying) return;
    if (player.duration - seconds <= 2.0) {
        [self beginHandoff];
    } else if (seconds > 0) {
        [self endHandoff];
#if TARGET_OS_IOS
        self.requested = NO;
#endif
    }
    if (seconds > 0) self.notify(self.token, "progress", llround(1000 * seconds));
}

- (void)startClock {
    [self endClock];
    self.clock = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(self.clock, dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC),
                              250 * NSEC_PER_MSEC, 25 * NSEC_PER_MSEC);
    __weak RadioPlayer *weakSelf = self;
    dispatch_source_set_event_handler(self.clock, ^{ [weakSelf tick]; });
    dispatch_resume(self.clock);
}

- (void)discardPlayer {
    [self endClock];
#if MICROPANDORA_CARPLAY
    self.watching = NO;
    stopCarVideo();
#endif
    self.player.delegate = nil;
    [self.player stop];
    self.player = nil;
    self.visualizer = nil;
}

- (void)selectToken:(uint64_t)token volume:(float)volume {
    if (token) [self beginHandoff];
    [self discardPlayer];
    self.token = token;
    self.level = volume;
    self.paused = NO;
    if (!token) {
        [self endHandoff];
#if TARGET_OS_IOS
        self.requested = NO;
        if (self.active)
            [AVAudioSession.sharedInstance setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
#endif
        self.active = NO;
    }
}

- (void)fail {
    [self discardPlayer];
    [self endHandoff];
    self.notify(self.token, "failed", 0);
}

- (void)pausePlayback {
    if (self.paused) return;
    self.paused = YES;
    [self.player pause];
#if MICROPANDORA_CARPLAY
    if (self.watching && carVideoClock(-1, YES, self.level) == -1) [self restoreAudio];
#endif
    [self endClock];
    [self endHandoff];
#if TARGET_OS_IOS
    self.requested = NO;
#endif
}

- (void)play {
    self.paused = NO;
    if (!self.player || self.player.isPlaying) return;
#if TARGET_OS_IOS
    if (!self.active) {
        AVAudioSession *session = AVAudioSession.sharedInstance;
        // Playback automatically supports stereo A2DP. Don't enable a microphone
        // or a hands-free profile, or force the sample rate of the current route.
        if (![session setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault
               routeSharingPolicy:AVAudioSessionRouteSharingPolicyLongFormAudio options:0 error:nil] ||
            ![session setActive:YES error:nil]) {
            [self pausePlayback];
            self.notify(self.token, "disconnected", 0);
            return;
        }
        self.active = YES;
    }
#endif
#if MICROPANDORA_CARPLAY
    if (self.watching) {
        [self startClock];
        [self tick];
        return;
    }
#endif
    // Avoid an abrupt jump from digital silence on the first decoded frame.
    self.player.volume = 0;
    if (![self.player prepareToPlay] || ![self.player play]) {
        [self fail];
        return;
    }
    [self.player setVolume:self.level fadeDuration:0.012];
    [self startClock];
}

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)success {
    if (player != self.player) return;
    if (!success) {
        [self fail];
        return;
    }
    if (!self.paused) [self beginHandoff];
    int64_t duration = llround(1000 * player.duration);
    [self discardPlayer];
    self.notify(self.token, "finished", duration);
}

- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(NSError *)error {
    if (player == self.player) [self fail];
}
@end

// ctypes can submit operations from several workers. Only this native queue
// mutates the player. Tokens reject a download completed after a skip or stop.
static RadioPlayer *radio;

void registerRadioAudio(RadioEvent notify) {
    radio = [RadioPlayer new];
    radio.notify = notify;
}

void radioSelect(uint64_t token, float level) {
    dispatch_async(dispatch_get_main_queue(), ^{ [radio selectToken:token volume:level]; });
}

void radioPlay(uint64_t token, const void *bytes, size_t count) {
    @autoreleasepool {
        NSData *data = [[NSData alloc] initWithBytes:bytes length:count];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (token != radio.token || radio.player) return;
            radio.player = [[AVAudioPlayer alloc] initWithData:data error:nil];
            if (!radio.player) {
                [radio fail];
                return;
            }
            radio.player.delegate = radio;
            if (!radio.paused) [radio play];
        });
    }
}

void radioPause(uint64_t token, bool paused) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (token != radio.token) return;
        if (paused) [radio pausePlayback];
        else [radio play];
    });
}

void radioVolume(uint64_t token, float volume) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (token != radio.token) return;
        radio.level = volume;
        [radio.player setVolume:volume fadeDuration:0.025];
    });
}

#if MICROPANDORA_CARPLAY
// CarPlay actions arrive on the main queue with the selected song's token.
void radioCarVideo(uint64_t token, const char *action) {
    if (token == radio.token && action) [radio carVideo:@(action)];
}
#endif

// These two queries are made by Qt on the main thread only.
bool radioSpectrum(uint8_t *bars) {
#if TARGET_OS_IOS
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return false;
#endif
    AVAudioPlayer *player = radio.player;
    if (!player.data || radio.paused) return false;
    double seconds = player.currentTime;
#if MICROPANDORA_CARPLAY
    if (radio.watching) {
        seconds = currentCarVideoPosition();
        if (seconds < 0) return false;
    } else
#endif
    if (!player.isPlaying) return false;
#if TARGET_OS_IOS
    if (seconds < 0.25) return false;
#endif
    if (!radio.visualizer) radio.visualizer = [[RadioSpectrum alloc] initWithData:player.data];
    return [radio.visualizer readAtTime:seconds bands:bars];
}

double radioOutput(int *channels) {
#if TARGET_OS_IOS
    AVAudioSession *session = AVAudioSession.sharedInstance;
    *channels = (int)session.outputNumberOfChannels;
    return session.sampleRate;
#else
    *channels = (int)radio.player.numberOfChannels;
    return radio.player.format.sampleRate;
#endif
}
