#import <Foundation/Foundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <TargetConditionals.h>
#if TARGET_OS_IOS
#import <AVFAudio/AVFAudio.h>
#import <Network/Network.h>
#import <UIKit/UIKit.h>
static nw_path_monitor_t monitor;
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
    dispatch_async(dispatch_get_main_queue(), ^{
        MPRemoteCommandCenter *center = MPRemoteCommandCenter.sharedCommandCenter;
        center.likeCommand.enabled = center.dislikeCommand.enabled = canRate;
        center.likeCommand.active = loved;
        center.dislikeCommand.active = banned;
    });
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
    monitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(monitor, dispatch_get_main_queue());
    nw_path_monitor_set_update_handler(monitor, ^(nw_path_t path) {
        // A path that requires a connection can be brought up by a request.
        handler(nw_path_get_status(path) == nw_path_status_unsatisfied ? "network-lost" : "network-ready");
    });
    nw_path_monitor_start(monitor);
#endif
}

#if TARGET_OS_IOS
// Called on the native main queue, independent of Qt's foreground event loop.
static void publishPhoneTrack(NSMutableDictionary *metadata, NSString *source, BOOL canSkip) {
    static NSMutableDictionary *latest;
    static NSString *coverSource;
    static MPMediaItemArtwork *artwork;
    MPRemoteCommandCenter.sharedCommandCenter.nextTrackCommand.enabled = canSkip;
    latest = metadata;
    BOOL changed = ![source isEqualToString:coverSource];
    if (changed) {
        coverSource = source;
        artwork = nil;
    }
    if (artwork) metadata[MPMediaItemPropertyArtwork] = artwork;
    MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = metadata;
    if (!changed || !source.length) return;

    // The lock screen can ask for the cover again on every wake. Prepare it
    // once away from the player, then cache the requested display sizes.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSURL *url = [NSURL URLWithString:source];
        if (!url.isFileURL) return;
        UIImage *image = [UIImage imageWithContentsOfFile:url.path];
        UIImage *prepared = [image imageByPreparingForDisplay] ?: image;
        if (!prepared) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (coverSource != source || !latest) return;
            NSCache *sizes = [NSCache new];
            sizes.countLimit = 3;
            artwork = [[MPMediaItemArtwork alloc] initWithBoundsSize:prepared.size
                requestHandler:^UIImage *(CGSize size) {
                    if (size.width <= 0 || size.height <= 0) return prepared;
                    NSValue *key = [NSValue valueWithCGSize:size];
                    UIImage *thumbnail = [sizes objectForKey:key];
                    if (!thumbnail) {
                        thumbnail = [prepared imageByPreparingThumbnailOfSize:size] ?: prepared;
                        [sizes setObject:thumbnail forKey:key];
                    }
                    return thumbnail;
                }];
            // A pause or resume may have arrived while we were decoding.
            latest[MPMediaItemPropertyArtwork] = artwork;
            MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo = latest;
        });
    });
}
#else
static MPMediaItemArtwork *coverForURL(NSString *source) {
    static NSString *lastSource;
    static MPMediaItemArtwork *artwork;
    if ([source isEqualToString:lastSource]) return artwork;
    lastSource = [source copy];
    NSURL *url = [NSURL URLWithString:source];
    PlayerCover *image = url.isFileURL ? [[PlayerCover alloc] initWithContentsOfFile:url.path] : nil;
    artwork = image ? [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size
        requestHandler:^PlayerCover *(CGSize size) {
            return image;
        }] : nil;
    return artwork;
}

// Only change this application's Now Playing session. The global menu bar
// preference and other media players remain untouched.
static BOOL islandVisible;
static NSDictionary *currentTrack;
static BOOL currentPlaying;
static BOOL published;

static void publishMacTrack(void) {
    MPNowPlayingInfoCenter *info = MPNowPlayingInfoCenter.defaultCenter;
    if (islandVisible || !currentTrack) {
        if (published) {
            info.nowPlayingInfo = nil;
            info.playbackState = MPNowPlayingPlaybackStateStopped;
            published = NO;
        }
        return;
    }
    info.nowPlayingInfo = currentTrack;
    info.playbackState = currentPlaying ? MPNowPlayingPlaybackStatePlaying : MPNowPlayingPlaybackStatePaused;
    published = YES;
}

void setIslandVisible(BOOL visible, BOOL active) {
    islandVisible = visible;
    if (!active) currentTrack = nil;
    publishMacTrack();
}
#endif

void updateNowPlaying(const char *title, const char *artist, const char *album, const char *artURL,
                      double duration, double elapsed, bool playing, bool canSkip) {
#if TARGET_OS_OSX
    MPRemoteCommandCenter.sharedCommandCenter.nextTrackCommand.enabled = canSkip;
#endif
    if (!title[0]) {
#if TARGET_OS_OSX
        coverForURL(@"");
        currentTrack = nil;
        publishMacTrack();
#else
        dispatch_async(dispatch_get_main_queue(), ^{ publishPhoneTrack(nil, @"", NO); });
#endif
        return;
    }
    @autoreleasepool {
        NSMutableDictionary *metadata = [@{
            MPMediaItemPropertyTitle: [NSString stringWithUTF8String:title],
            MPMediaItemPropertyPlaybackDuration: @(duration),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: @(elapsed),
            MPNowPlayingInfoPropertyPlaybackRate: @(playing ? 1.0 : 0.0)
        } mutableCopy];
        if (artist[0]) metadata[MPMediaItemPropertyArtist] = [NSString stringWithUTF8String:artist];
        if (album[0]) metadata[MPMediaItemPropertyAlbumTitle] = [NSString stringWithUTF8String:album];
#if TARGET_OS_OSX
        MPMediaItemArtwork *art = coverForURL([NSString stringWithUTF8String:artURL]);
        if (art) metadata[MPMediaItemPropertyArtwork] = art;
        currentTrack = metadata;
        currentPlaying = playing;
        publishMacTrack();
#else
        metadata[MPNowPlayingInfoPropertyMediaType] = @(MPNowPlayingInfoMediaTypeAudio);
        metadata[MPNowPlayingInfoPropertyIsLiveStream] = @NO;
        metadata[MPNowPlayingInfoPropertyDefaultPlaybackRate] = @1.0;
        NSString *source = [NSString stringWithUTF8String:artURL];
        dispatch_async(dispatch_get_main_queue(), ^{ publishPhoneTrack(metadata, source, canSkip); });
#endif
    }
}
