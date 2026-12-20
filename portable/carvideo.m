#import "carvideo.h"
#import "visualizer.h"
#import <AVFoundation/AVFoundation.h>

// The host alone determines when video can be displayed. There is no
// presentation window, screen capture, display link or custom CarPlay view.
static MPVisualMovie *job;
static AVPlayer *moviePlayer;
static id ended;
static BOOL finished, watching, playing;
static double position;
static CFTimeInterval lastAdvance;

static void resetMovie(MPCarVideoState state) {
    [moviePlayer pause];
    [moviePlayer replaceCurrentItemWithPlayerItem:nil];
    if (ended) [NSNotificationCenter.defaultCenter removeObserver:ended];
    ended = nil;
    moviePlayer = nil;
    job.cancelled = YES;
    job = nil;
    if (watching) setVideoPresentation(NO,position);
    watching = playing = finished = NO;
    carVideoChanged(state);
}

double stopCarVideo(void) {
    double saved = watching ? position : -1;
    if (job) resetMovie(MPVideoIdle);
    return saved;
}

static void reportProgress(MPVisualMovie *render) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{
        if (job == render && !moviePlayer && !render.cancelled) {
            carVideoProgress(render.progress);
            reportProgress(render);
        }
    });
}

void prepareCarVideo(const void *bytes, size_t length) {
    NSDictionary *source = carVideoSource();
    if (!source || job || !bytes || !length) return;
    MPVisualMovie *render = [[MPVisualMovie alloc] initWithState:source];
    job = render;
    NSData *audio = [NSData dataWithBytes:bytes length:length];
    carVideoChanged(MPVideoRendering);
    reportProgress(render);
    static dispatch_queue_t queue;
    if (!queue) queue = dispatch_queue_create("car.movie",DISPATCH_QUEUE_SERIAL);
    dispatch_async(queue, ^{
        BOOL ok = !render.cancelled && [render encode:audio];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (job != render) return;
            NSDictionary *current = carVideoSource();
            if (!ok || ![current[@"stream"] isEqual:source[@"stream"]]) {
                resetMovie(MPVideoFailed);
                return;
            }
            moviePlayer = [AVPlayer playerWithURL:render.url];
            moviePlayer.allowsExternalPlayback = YES;
            moviePlayer.audiovisualBackgroundPlaybackPolicy = AVPlayerAudiovisualBackgroundPlaybackPolicyContinuesIfPossible;
            ended = [NSNotificationCenter.defaultCenter addObserverForName:AVPlayerItemDidPlayToEndTimeNotification
                object:moviePlayer.currentItem queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *event) {
                if (event.object == moviePlayer.currentItem) finished = YES;
            }];
            carVideoChanged(MPVideoReady);
        });
    });
}

// A negative start polls the current item. Nonnegative values transfer the
// transport from AVAudioPlayer. -1 returns to audio, -2 advances Pandora.
double carVideoClock(double start, bool paused, double volume) {
    if (finished) return -2;
    if (!moviePlayer || moviePlayer.status == AVPlayerStatusFailed ||
        moviePlayer.currentItem.status == AVPlayerItemStatusFailed || !carVideoSource()) return -1;
    if (start >= 0) {
        watching = YES;
        position = start;
        lastAdvance = CFAbsoluteTimeGetCurrent();
        [moviePlayer seekToTime:CMTimeMakeWithSeconds(start,1000) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
        setVideoPresentation(YES,position);
        carVideoChanged(MPVideoPlaying);
    }
    if (!watching) return -1;
    moviePlayer.volume = volume;
    if (paused && playing) [moviePlayer pause];
    if (!paused && !playing) {
        // A long user pause is not a decoder stall.
        lastAdvance = CFAbsoluteTimeGetCurrent();
        [moviePlayer play];
    }
    playing = !paused;
    double clock = CMTimeGetSeconds(moviePlayer.currentTime);
    if (isfinite(clock) && clock > position) {
        lastAdvance = CFAbsoluteTimeGetCurrent();
        position = clock;
    }
    if (paused) lastAdvance = CFAbsoluteTimeGetCurrent();
    if (CFAbsoluteTimeGetCurrent()-lastAdvance > 6) return -1;
    return position;
}

// The foreground iPhone visualizer samples the source audio at the active
// transport clock even if the AVAudioPlayer was paused for parked playback.
// This query cannot start or stop video, change routes, or seek the movie.
double currentCarVideoPosition(void) {
    if (!watching || !moviePlayer || !playing || finished) return -1;
    double clock = CMTimeGetSeconds(moviePlayer.currentTime);
    return isfinite(clock) ? MAX(position, clock) : position;
}
