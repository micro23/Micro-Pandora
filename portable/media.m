#import <Foundation/Foundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <TargetConditionals.h>
#if TARGET_OS_IOS
#import <AVFAudio/AVFAudio.h>
#import <Network/Network.h>
#import <UIKit/UIKit.h>
static nw_path_monitor_t monitor;
typedef UIImage PlayerCover;
#elif TARGET_OS_OSX
#import <AppKit/AppKit.h>
typedef NSImage PlayerCover;

void presentPlayerApp(void) {
    // A Qt window is still "visible" while AppKit has the application hidden.
    if (NSApp.hidden) [NSApp unhide:nil];
    if (!NSApp.active) [NSApp activate];
}
#endif

typedef void (*CommandHandler)(const char *);

static void connectCommand(MPRemoteCommand *command, const char *name, CommandHandler handler) {
    [command addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        handler(name);
        return MPRemoteCommandHandlerStatusSuccess;
    }];
}

#if TARGET_OS_IOS
// MediaPlayer also serves vehicles and lock screens that have no app scene.
static void connectRating(MPFeedbackCommand *command, NSString *title, const char *rating, CommandHandler handler) {
    command.localizedTitle = title;
    command.enabled = NO;
    [command addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        MPFeedbackCommandEvent *feedback = (MPFeedbackCommandEvent *)event;
        if (feedback.isNegative && ![(MPFeedbackCommand *)event.command isActive])
            return MPRemoteCommandHandlerStatusNoActionableNowPlayingItem;
        handler(feedback.isNegative ? "unrate" : rating);
        return MPRemoteCommandHandlerStatusSuccess;
    }];
}

void updateFeedback(bool canRate, bool loved, bool banned) {
    MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
    center.likeCommand.enabled = center.dislikeCommand.enabled = canRate;
    center.likeCommand.active = loved;
    center.dislikeCommand.active = banned;
}
#endif

void registerCommands(CommandHandler handler) {
    MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
    connectCommand(center.playCommand, "resume", handler);
    connectCommand(center.pauseCommand, "pause", handler);
    connectCommand(center.togglePlayPauseCommand, "toggle", handler);
    connectCommand(center.nextTrackCommand, "next", handler);
    connectCommand(center.stopCommand, "stop", handler);
    center.previousTrackCommand.enabled = NO;
#if TARGET_OS_IOS
    connectRating(center.likeCommand, @"Thumbs up", "like", handler);
    connectRating(center.dislikeCommand, @"Thumbs down", "dislike", handler);
    [AVAudioSession.sharedInstance setCategory:AVAudioSessionCategoryPlayback error:nil];
    monitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(monitor, dispatch_get_main_queue());
    nw_path_monitor_set_update_handler(monitor, ^(nw_path_t path) {
        // A path that requires a connection can be brought up by a request.
        handler(nw_path_get_status(path) == nw_path_status_unsatisfied ? "network-lost" : "network-ready");
    });
    nw_path_monitor_start(monitor);
#endif
}

static MPMediaItemArtwork *coverForURL(NSString *source) {
    static NSString *lastSource;
    static MPMediaItemArtwork *artwork;
    if ([source isEqualToString:lastSource]) return artwork;
    lastSource = [source copy];
    NSURL *url = [NSURL URLWithString:source];
    PlayerCover *image = url.isFileURL ? [[PlayerCover alloc] initWithContentsOfFile:url.path] : nil;
    artwork = image ? [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size
        requestHandler:^PlayerCover *(CGSize size) {
#if TARGET_OS_IOS
            return [image imageByPreparingThumbnailOfSize:size] ?: image;
#else
            return image;
#endif
        }] : nil;
    return artwork;
}

void updateNowPlaying(const char *title, const char *artist, const char *album, const char *artURL,
                      double duration, double elapsed, bool playing, bool canSkip) {
    MPNowPlayingInfoCenter *info = MPNowPlayingInfoCenter.defaultCenter;
    MPRemoteCommandCenter.sharedCommandCenter.nextTrackCommand.enabled = canSkip;
    if (!title[0]) {
        info.nowPlayingInfo = nil;
        coverForURL(@"");
#if TARGET_OS_OSX
        info.playbackState = MPNowPlayingPlaybackStateStopped;
#endif
        return;
    }
    NSMutableDictionary *metadata = [@{
        MPMediaItemPropertyTitle: [NSString stringWithUTF8String:title],
        MPMediaItemPropertyPlaybackDuration: @(duration),
        MPNowPlayingInfoPropertyElapsedPlaybackTime: @(elapsed),
        MPNowPlayingInfoPropertyPlaybackRate: @(playing ? 1.0 : 0.0)
    } mutableCopy];
    if (artist[0]) metadata[MPMediaItemPropertyArtist] = [NSString stringWithUTF8String:artist];
    if (album[0]) metadata[MPMediaItemPropertyAlbumTitle] = [NSString stringWithUTF8String:album];
    MPMediaItemArtwork *art = coverForURL([NSString stringWithUTF8String:artURL]);
    if (art) metadata[MPMediaItemPropertyArtwork] = art;
    info.nowPlayingInfo = metadata;
#if TARGET_OS_OSX
    info.playbackState = playing ? MPNowPlayingPlaybackStatePlaying : MPNowPlayingPlaybackStatePaused;
#endif
}
