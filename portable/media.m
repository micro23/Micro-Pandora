#import <Foundation/Foundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <TargetConditionals.h>
#if TARGET_OS_IOS
#import <AVFAudio/AVFAudio.h>
#import <Network/Network.h>
#import <UIKit/UIKit.h>
#import "visualizer.h"
#import <string.h>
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
        if (event.command == MPRemoteCommandCenter.sharedCommandCenter.bookmarkCommand)
            handler(feedback.isNegative ? "removePin" : "addPin");
        else handler(feedback.isNegative ? "unrate" : rating);
        return MPRemoteCommandHandlerStatusSuccess;
    }];
}

static void observeAudioSession(CommandHandler handler) {
    AVAudioSession *audio = AVAudioSession.sharedInstance;
    [audio setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault options:0 error:NULL];
    NSNotificationCenter *events = NSNotificationCenter.defaultCenter;
    [events addObserverForName:AVAudioSessionInterruptionNotification object:audio
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *event) {
        NSDictionary *info = event.userInfo;
        if ([info[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue] == AVAudioSessionInterruptionTypeBegan) {
            handler("interrupt");
        } else {
            NSUInteger options = [info[AVAudioSessionInterruptionOptionKey] unsignedIntegerValue];
            BOOL resume = (options & AVAudioSessionInterruptionOptionShouldResume) != 0;
            handler(resume ? "interrupt-resume" : "interrupt-end");
        }
    }];
    [events addObserverForName:AVAudioSessionRouteChangeNotification object:audio
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *event) {
        if ([event.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue]
            != AVAudioSessionRouteChangeReasonOldDeviceUnavailable) return;
        // Never continue through the handset speaker when leaving the car or
        // unplugging headphones. Ignore handoffs to another external output.
        for (AVAudioSessionPortDescription *port in audio.currentRoute.outputs) {
            if ([port.portType isEqual:AVAudioSessionPortBuiltInSpeaker] ||
                [port.portType isEqual:AVAudioSessionPortBuiltInReceiver]) {
                handler("pause");
                break;
            }
        }
    }];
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
    connectCommand(center.previousTrackCommand, "previousStation", handler);
    connectRating(center.likeCommand, @"Thumbs up", "like", handler);
    connectRating(center.dislikeCommand, @"Thumbs down", "dislike", handler);
    connectRating(center.bookmarkCommand, @"Pin station", "addPin", handler);
    observeAudioSession(handler);
    monitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(monitor, dispatch_get_main_queue());
    nw_path_monitor_set_update_handler(monitor, ^(nw_path_t path) {
        // A path that requires a connection can be brought up by a request.
        handler(nw_path_get_status(path) == nw_path_status_unsatisfied ? "network-lost" : "network-ready");
    });
    nw_path_monitor_start(monitor);
#endif
}

#if TARGET_OS_OSX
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

void updateNowPlaying(const char *title, const char *artist, const char *album, const char *artURL,
                      double duration, double elapsed, bool playing, bool canSkip) {
    MPRemoteCommandCenter.sharedCommandCenter.nextTrackCommand.enabled = canSkip;
    if (!title[0]) {
        coverForURL(@"");
        currentTrack = nil;
        publishMacTrack();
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
    currentTrack = metadata;
    currentPlaying = playing;
    publishMacTrack();
}
#elif TARGET_OS_IOS

// Never update metadata on a display or audio tick. MediaPlayer requests
// a loop only for surfaces that can animate it. Every other surface uses
// the exact first frame and the shared player clock.
static UIImage *coverImage;
static NSArray *coverKey;
static BOOL videoPresentation;
static BOOL usingAudioSession;
static NSDictionary *lastPhoneState;
static NSData *artworkSpectrum;
static NSMutableDictionary<NSString *,MPMediaItemAnimatedArtwork *> *animations API_AVAILABLE(ios(26.0));

UIImage *microPandoraCover(NSDictionary *state) {
    NSString *source = state[@"artUrl"] ?: @"";
    NSDictionary *theme = state[@"theme"] ?: @{}, *art = state[@"art"] ?: @{};
    BOOL frame = [state[@"frame"] boolValue];
    NSArray *key = @[source, theme, art, @(frame)];
    if (coverImage && [key isEqual:coverKey]) return coverImage;
    coverKey = key;
    if (@available(iOS 26.0, *)) animations = nil;
    if (!frame) {
        NSURL *url = [NSURL URLWithString:source.length ? source : art[@"fallback"] ?: @""];
        if (url.isFileURL && (coverImage = [UIImage imageWithContentsOfFile:url.path])) return coverImage;
    }
    MPStage *stage = [[MPStage alloc] initWithState:state square:YES];
    CGImageRef bitmap = [stage copyCover];
    coverImage = bitmap ? [UIImage imageWithCGImage:bitmap] : [UIImage systemImageNamed:@"waveform.circle.fill"];
    if (bitmap) CGImageRelease(bitmap);
    return coverImage;
}

static BOOL wantsArtwork(NSDictionary *state) {
    if (@available(iOS 26.0, *)) {
        if (![state[@"stream"] length] || ![state[@"track"] length] || ![state[@"frame"] boolValue]
            || [state[@"art"][@"style"] intValue] == 3 || NSProcessInfo.processInfo.lowPowerModeEnabled
            || UIAccessibilityIsReduceMotionEnabled()) return NO;
        NSArray *keys = MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys;
        return [keys containsObject:MPNowPlayingInfoProperty1x1AnimatedArtwork] ||
               [keys containsObject:MPNowPlayingInfoProperty3x4AnimatedArtwork];
    }
    return NO;
}

static MPMediaItemAnimatedArtwork *movingCover(NSString *key, NSDictionary *state) API_AVAILABLE(ios(26.0)) {
    if (animations[key]) return animations[key];
    if (!animations) animations = [NSMutableDictionary dictionary];
    static dispatch_queue_t queue;
    if (!queue) queue = dispatch_queue_create("art.loop", DISPATCH_QUEUE_SERIAL);
    NSMutableDictionary *variant = state.mutableCopy;
    variant[@"portrait"] = @([key isEqual:MPNowPlayingInfoProperty3x4AnimatedArtwork]);
    variant[@"spectrum"] = artworkSpectrum;
    __block MPVisualMovie *loop;
    __block UIImage *preview;
    animations[key] = [[MPMediaItemAnimatedArtwork alloc] initWithArtworkID:NSUUID.UUID.UUIDString
        previewImageRequestHandler:^(CGSize size, void (^completion)(UIImage *)) {
            dispatch_async(queue, ^{
                if (!preview) {
                    MPStage *stage = [[MPStage alloc] initWithState:variant square:YES];
                    CGImageRef frame = [stage copyCover];
                    if (frame) {
                        preview = [UIImage imageWithCGImage:frame];
                        CGImageRelease(frame);
                    }
                }
                completion(preview);
            });
        } videoAssetFileURLRequestHandler:^(CGSize size, void (^completion)(NSURL *)) {
            dispatch_async(queue, ^{
                if (!loop) {
                    MPVisualMovie *job = [[MPVisualMovie alloc] initWithState:variant];
                    if ([job encode:nil]) loop = job;
                }
                completion(loop.url);
            });
        }];
    return animations[key];
}

static void publishPhoneState(NSDictionary *state) {
    MPRemoteCommandCenter *commands = MPRemoteCommandCenter.sharedCommandCenter;
    BOOL active = [state[@"track"] length] && [state[@"title"] length];
    // iOS infers the transport state from the audio session. A suspended
    // Qt sink can keep that session alive even with a zero media rate.
    BOOL audible = active && [state[@"playing"] boolValue];
    if (audible != usingAudioSession) {
        usingAudioSession = audible;
        if (audible) [AVAudioSession.sharedInstance setActive:YES error:NULL];
        else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            if (!usingAudioSession) [AVAudioSession.sharedInstance setActive:NO error:NULL];
        });
    }
    commands.previousTrackCommand.enabled = active && [state[@"previousStation"] length] > 0;
    commands.nextTrackCommand.enabled = active && [state[@"canSkip"] boolValue];
    commands.likeCommand.enabled = commands.dislikeCommand.enabled = active && [state[@"canRate"] boolValue];
    commands.likeCommand.active = active && [state[@"loved"] boolValue];
    commands.dislikeCommand.active = active && [state[@"thumbedDown"] boolValue];
    commands.bookmarkCommand.enabled = active && [state[@"canPin"] boolValue];
    commands.bookmarkCommand.active = active && [state[@"pinned"] boolValue];
    MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
    if (!active) {
        center.nowPlayingInfo = nil;
        return;
    }

    double duration = MAX(0, [state[@"duration"] doubleValue]);
    double elapsed = MAX(0, [state[@"elapsed"] doubleValue]);
    NSMutableDictionary *metadata = [@{
        MPMediaItemPropertyTitle: state[@"title"],
        MPNowPlayingInfoPropertyMediaType: @(videoPresentation ? MPNowPlayingInfoMediaTypeVideo : MPNowPlayingInfoMediaTypeAudio),
        MPNowPlayingInfoPropertyDefaultPlaybackRate: @1.0,
        MPNowPlayingInfoPropertyElapsedPlaybackTime: @(duration ? MIN(elapsed, duration) : elapsed),
        MPNowPlayingInfoPropertyPlaybackRate: @([state[@"playing"] boolValue] ? 1.0 : 0.0)
    } mutableCopy];
    if (duration) metadata[MPMediaItemPropertyPlaybackDuration] = @(duration);
    if ([state[@"artist"] length]) metadata[MPMediaItemPropertyArtist] = state[@"artist"];
    if ([state[@"album"] length]) metadata[MPMediaItemPropertyAlbumTitle] = state[@"album"];
    else if ([state[@"station"] length]) metadata[MPMediaItemPropertyAlbumTitle] = state[@"station"];
    if ([state[@"stationPath"] length]) metadata[MPNowPlayingInfoCollectionIdentifier] = state[@"stationPath"];
    UIImage *image = microPandoraCover(state);
    if (image) metadata[MPMediaItemPropertyArtwork] = [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size
        requestHandler:^UIImage *(CGSize size) {
            if (size.width <= 0 || size.height <= 0) return image;
            return [image imageByPreparingThumbnailOfSize:size] ?: image;
        }];
    if (@available(iOS 26.0, *)) {
        if (image && !videoPresentation && artworkSpectrum && wantsArtwork(state)) {
            for (NSString *key in @[MPNowPlayingInfoProperty1x1AnimatedArtwork,MPNowPlayingInfoProperty3x4AnimatedArtwork])
                if ([MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys containsObject:key])
                    metadata[key] = movingCover(key,state);
        }
    }
    center.nowPlayingInfo = metadata;
}

bool updatePhoneNowPlaying(const char *json) {
    NSData *data = [NSData dataWithBytes:json length:strlen(json)];
    NSDictionary *state = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![state isKindOfClass:NSDictionary.class]) return false;
    if (![lastPhoneState[@"stream"] isEqual:state[@"stream"]] || ![lastPhoneState[@"track"] isEqual:state[@"track"]]) {
        artworkSpectrum = nil;
        if (@available(iOS 26.0, *)) animations = nil;
    }
    lastPhoneState = state;
    if (![state[@"track"] length]) {
        if (@available(iOS 26.0, *)) animations = nil;
        coverKey = nil;
        coverImage = nil;
    }
    publishPhoneState(state);
    return !artworkSpectrum && wantsArtwork(state);
}

// Called once per eligible song by the existing Qt audio tap. Never update
// the dashboard, metadata, or cover image for every decoder buffer.
void updatePhoneSpectrum(const char *stream, const void *bytes, size_t count, double elapsed) {
    if (!bytes || !stream || count != MPArtworkFrames*MPBands || artworkSpectrum ||
        ![lastPhoneState[@"stream"] isEqual:@(stream)]) return;
    artworkSpectrum = [NSData dataWithBytes:bytes length:count];
    if (!videoPresentation && wantsArtwork(lastPhoneState)) {
        NSMutableDictionary *current = lastPhoneState.mutableCopy;
        current[@"elapsed"] = @(elapsed);
        publishPhoneState(current);
    }
}

void setVideoPresentation(BOOL active, double seconds) {
    if (videoPresentation == active) return;
    videoPresentation = active;
    if (!lastPhoneState) return;
    NSMutableDictionary *current = lastPhoneState.mutableCopy;
    current[@"elapsed"] = @(seconds);
    publishPhoneState(current);
}
#endif
